import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uygulama_projesi/features/chat/chat_model.dart';
import 'package:uygulama_projesi/features/chat/chat_page.dart';
import 'package:uygulama_projesi/features/chat/presence_model.dart';
import 'package:uygulama_projesi/features/friends/friends_model.dart';
import 'package:uygulama_projesi/features/profile/profile_model.dart';
import 'package:uygulama_projesi/features/profile/profile_pages.dart';
import 'package:uygulama_projesi/features/profile/report_user_sheet.dart';
import 'package:uygulama_projesi/features/profile/user_profile_page.dart';

void main() {
  final baseNow = DateTime(2026, 5, 10, 15, 0);
  const alice = ProfileRecord(
    uid: 'alice',
    displayName: 'Alice',
    username: 'alice_tr',
    bio: 'Merhaba ENANO',
  );
  const bob = ProfileRecord(
    uid: 'bob',
    displayName: 'Bob',
    username: 'bob_dev',
    bio: 'Flutter geliştirici',
  );

  test('ReportCategory maps strictly to firestore.rules allowlist and guarantees non-empty details', () {
    const allowed = {'spam', 'harassment', 'inappropriate', 'other'};
    for (final category in ReportCategory.values) {
      expect(allowed.contains(category.firestoreCategory), isTrue);
      expect(category.buildDetailsPayload(''), category.label);
      expect(
        category.buildDetailsPayload('   ').isNotEmpty,
        isTrue,
      );
      expect(
        category.buildDetailsPayload('Rahatsız edici mesaj'),
        '${category.label}: Rahatsız edici mesaj',
      );
      final huge = 'a' * 2500;
      expect(
        category.buildDetailsPayload(huge).length,
        ReportRules.maxFirestoreDetailsLength,
      );
    }
  });

  testWidgets('UserProfilePage own profile redirects to ProfileEditPage', (
    tester,
  ) async {
    final friendsRepo = _FakeFriendsRepo();
    final presenceRepo = _FakePresenceRepo();
    final profileRepo = _FakeProfileRepo(alice);
    addTearDown(presenceRepo.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: UserProfilePage(
          currentUid: 'alice',
          profile: alice,
          friendsRepository: friendsRepo,
          presenceRepository: presenceRepo,
          profileRepository: profileRepo,
          nowProvider: () => baseNow,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('user-profile-display-name')), findsOneWidget);
    expect(find.text('Merhaba ENANO'), findsOneWidget);
    expect(find.byKey(const Key('user-profile-edit-button')), findsOneWidget);
    expect(find.byKey(const Key('profile-report-button')), findsNothing);
    expect(find.byType(BackdropFilter), findsNothing);

    await tester.tap(find.byKey(const Key('user-profile-edit-button')));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileEditPage), findsOneWidget);
  });

  testWidgets('UserProfilePage handles send, cancel, incoming accept/decline, message, remove, block, unblock', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final friendsRepo = _FakeFriendsRepo();
    final presenceRepo = _FakePresenceRepo(
      initial: PresenceRecord(
        uid: 'bob',
        isOnline: true,
        lastSeenAt: baseNow.subtract(const Duration(seconds: 30)),
      ),
    );
    final chatRepo = _FakeChatRepo();
    final statesSeen = <FriendRelationshipState>[];
    addTearDown(presenceRepo.dispose);
    addTearDown(chatRepo.dispose);

    // 1) None -> Send request -> Cancel request
    await tester.pumpWidget(
      MaterialApp(
        home: UserProfilePage(
          currentUid: 'alice',
          profile: bob,
          initialState: FriendRelationshipState.none,
          friendsRepository: friendsRepo,
          presenceRepository: presenceRepo,
          chatRepository: chatRepo,
          nowProvider: () => baseNow,
          onRelationshipChanged: (state, _) => statesSeen.add(state),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Çevrimiçi'), findsOneWidget);
    expect(find.text('Flutter geliştirici'), findsOneWidget);
    await tester.tap(find.byKey(const Key('profile-add-friend-button')));
    await tester.pumpAndSettle();
    expect(friendsRepo.sentUids, ['bob']);
    expect(find.byKey(const Key('profile-cancel-request-button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('profile-cancel-request-button')));
    await tester.pumpAndSettle();
    expect(friendsRepo.cancelledUids, ['bob']);
    expect(find.byKey(const Key('profile-add-friend-button')), findsOneWidget);
    expect(statesSeen, [
      FriendRelationshipState.outgoingPending,
      FriendRelationshipState.none,
    ]);

    // 2) Incoming pending -> Accept / Decline buttons present & accept works
    await tester.pumpWidget(
      MaterialApp(
        home: UserProfilePage(
          key: const ValueKey('incoming-view'),
          currentUid: 'alice',
          profile: bob,
          initialState: FriendRelationshipState.incomingPending,
          friendsRepository: friendsRepo,
          presenceRepository: presenceRepo,
          chatRepository: chatRepo,
          nowProvider: () => baseNow,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('profile-accept-request-button')), findsOneWidget);
    expect(find.byKey(const Key('profile-decline-request-button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('profile-accept-request-button')));
    await tester.pumpAndSettle();
    expect(friendsRepo.acceptedUids, ['bob']);
    expect(find.byKey(const Key('profile-message-button')), findsOneWidget);
    expect(find.byKey(const Key('profile-remove-friend-button')), findsOneWidget);

    // 3) Remove friend via confirm dialog
    await tester.tap(find.byKey(const Key('profile-remove-friend-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('profile-confirm-remove-button')));
    await tester.pumpAndSettle();
    expect(friendsRepo.removedUids, ['bob']);
    expect(find.byKey(const Key('profile-add-friend-button')), findsOneWidget);

    // 4) Block via confirm dialog -> Unblock
    ScaffoldMessenger.of(
      tester.element(find.byType(UserProfilePage)),
    ).hideCurrentSnackBar();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('profile-block-button')));
    await tester.tap(find.byKey(const Key('profile-block-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('profile-confirm-block-button')));
    await tester.pumpAndSettle();
    expect(friendsRepo.blockedUids, ['bob']);
    expect(find.byKey(const Key('profile-unblock-button')), findsOneWidget);

    ScaffoldMessenger.of(
      tester.element(find.byType(UserProfilePage)),
    ).hideCurrentSnackBar();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('profile-unblock-button')));
    await tester.tap(find.byKey(const Key('profile-unblock-button')));
    await tester.pumpAndSettle();
    expect(friendsRepo.unblockedUids, ['bob']);
    expect(find.byKey(const Key('profile-add-friend-button')), findsOneWidget);

    // 5) Incoming decline
    await tester.pumpWidget(
      MaterialApp(
        home: UserProfilePage(
          key: const ValueKey('decline-view'),
          currentUid: 'alice',
          profile: bob,
          initialState: FriendRelationshipState.incomingPending,
          friendsRepository: friendsRepo,
          presenceRepository: presenceRepo,
          chatRepository: chatRepo,
          nowProvider: () => baseNow,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('profile-decline-request-button')));
    await tester.pumpAndSettle();
    expect(friendsRepo.declinedUids, ['bob']);

    // 6) Message button opens ChatPage
    await tester.pumpWidget(
      MaterialApp(
        home: UserProfilePage(
          key: const ValueKey('friends-msg-view'),
          currentUid: 'alice',
          profile: bob,
          initialState: FriendRelationshipState.friends,
          friendsRepository: friendsRepo,
          presenceRepository: presenceRepo,
          chatRepository: chatRepo,
          nowProvider: () => baseNow,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('profile-message-button')));
    await tester.pumpAndSettle();
    expect(find.byType(ChatPage), findsOneWidget);
  });

  testWidgets('ReportUserSheet blocks empty reason, prevents self-report, enforces double-submit lock, and confirms success', (
    tester,
  ) async {
    final reportRepo = _FakeReportRepo();

    // Self report blocked
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReportUserSheet(
            reporterUid: 'alice',
            subjectUid: 'alice',
            subjectDisplayName: 'Alice',
            repository: reportRepo,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('report-self-warning')), findsOneWidget);
    expect(reportRepo.submissions, isEmpty);

    // Open via showReportUserSheet helper for full submit + SnackBar flow
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                key: const Key('open-report-sheet'),
                onPressed: () => showReportUserSheet(
                  context: context,
                  reporterUid: 'alice',
                  subjectUid: 'bob',
                  subjectDisplayName: 'Bob',
                  repository: reportRepo,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open-report-sheet')));
    await tester.pumpAndSettle();

    // Empty reason blocks submit
    await tester.ensureVisible(find.byKey(const Key('report-submit-button')));
    await tester.tap(find.byKey(const Key('report-submit-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('report-validation-error')), findsOneWidget);
    expect(reportRepo.submissions, isEmpty);

    // Select reason + enter note + double-tap submit while completer is pending
    final pendingSubmit = Completer<void>();
    reportRepo.nextCompleter = pendingSubmit;

    await tester.ensureVisible(
      find.byKey(const Key('report-reason-harassment')),
    );
    await tester.tap(find.byKey(const Key('report-reason-harassment')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('report-note-input')));
    await tester.enterText(
      find.byKey(const Key('report-note-input')),
      'Sürekli hakaret ediyor.',
    );
    await tester.pump();

    await tester.ensureVisible(find.byKey(const Key('report-submit-button')));
    await tester.tap(find.byKey(const Key('report-submit-button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('report-submit-button')));
    await tester.pump();

    expect(reportRepo.submissions.length, 1);
    expect(reportRepo.submissions.single.reason, ReportCategory.harassment);
    expect(reportRepo.submissions.single.note, 'Sürekli hakaret ediyor.');

    pendingSubmit.complete();
    await tester.pumpAndSettle();
    expect(find.text('Raporunuz alındı.'), findsOneWidget);
  });
}

class _SubmittedReport {
  const _SubmittedReport({
    required this.reporterUid,
    required this.subjectUid,
    required this.reason,
    required this.note,
  });

  final String reporterUid;
  final String subjectUid;
  final ReportCategory reason;
  final String note;
}

class _FakeReportRepo implements ReportDataSource {
  final List<_SubmittedReport> submissions = <_SubmittedReport>[];
  Completer<void>? nextCompleter;

  @override
  Future<void> submitReport({
    required String reporterUid,
    required String subjectUid,
    required ReportCategory reason,
    String note = '',
  }) async {
    submissions.add(
      _SubmittedReport(
        reporterUid: reporterUid,
        subjectUid: subjectUid,
        reason: reason,
        note: note,
      ),
    );
    final pending = nextCompleter;
    nextCompleter = null;
    if (pending != null) {
      await pending.future;
    }
  }
}

class _FakePresenceRepo implements PresenceDataSource {
  _FakePresenceRepo({PresenceRecord? initial}) : _current = initial;

  final PresenceRecord? _current;
  final _controller = StreamController<PresenceRecord?>.broadcast();

  Future<void> dispose() => _controller.close();

  @override
  Stream<PresenceRecord?> watchPresence(String uid) async* {
    yield _current;
    yield* _controller.stream;
  }

  @override
  Future<void> setOnline(String uid) async {}

  @override
  Future<void> setOffline(String uid) async {}
}

class _FakeProfileRepo implements ProfileDataSource {
  _FakeProfileRepo(this.record);

  final ProfileRecord record;

  @override
  Stream<ProfileRecord?> watchProfile(String uid) =>
      Stream<ProfileRecord?>.value(record);

  @override
  Future<ProfileRecord?> getProfile(String uid) async => record;

  @override
  Future<ProfileSaveResult> saveProfile({
    required String uid,
    required String displayName,
    required String bio,
    required String? username,
    required String avatarCharacter,
    required String avatarBackground,
    required String avatarPattern,
    required String profileBadge,
    String? photoUrl,
    String? bannerUrl,
    bool clearPhotoUrl = false,
    bool clearBannerUrl = false,
  }) async => ProfileSaveResult(
    profileSaved: true,
    usernameUpdated: false,
    savedProfile: record,
  );

  @override
  Future<PrivateProfileSettings> getOrCreatePrivateSettings({
    required String uid,
    required String email,
  }) async => PrivateProfileSettings(email: email, isPublic: true);

  @override
  Future<void> setProfileVisibility({
    required String uid,
    required String email,
    required bool isPublic,
  }) async {}
}

class _FakeChatRepo implements ChatDataSource {
  final _messages = StreamController<List<ChatMessageRecord>>.broadcast();
  final _typing = StreamController<ChatTypingRecord?>.broadcast();

  Future<void> dispose() async {
    await _messages.close();
    await _typing.close();
  }

  @override
  void clearCache() {}

  @override
  Stream<List<ChatThreadPreview>> watchThreads(String uid) =>
      Stream<List<ChatThreadPreview>>.value(const <ChatThreadPreview>[]);

  @override
  Future<void> verifyCanMessage({
    required String currentUid,
    required String peerUid,
  }) async {}

  @override
  Future<ChatThreadRecord> getOrCreateThread({
    required String currentUid,
    required String peerUid,
  }) async => ChatThreadRecord(
    path: 'directConversations/$currentUid/threads/$peerUid',
    firstUid: currentUid,
    secondUid: peerUid,
    memberUids: [currentUid, peerUid],
    createdByUid: currentUid,
  );

  @override
  Stream<List<ChatMessageRecord>> watchMessages({
    required String currentUid,
    required String peerUid,
    int limit = ChatFormatting.liveMessageLimit,
  }) async* {
    yield const <ChatMessageRecord>[];
    yield* _messages.stream;
  }

  @override
  Future<List<ChatMessageRecord>> loadOlderMessages({
    required String currentUid,
    required String peerUid,
    required ChatMessageRecord before,
    int limit = ChatFormatting.liveMessageLimit,
  }) async => const <ChatMessageRecord>[];

  @override
  Future<void> sendMessage({
    required String currentUid,
    required String peerUid,
    required String text,
    int retentionSeconds = 0,
    String? imageUrl,
    DateTime? imageExpiresAt,
  }) async {}

  @override
  Future<void> editMessage({
    required String currentUid,
    required String peerUid,
    required String messageId,
    required String text,
  }) async {}

  @override
  Future<void> deleteMessage({
    required String currentUid,
    required String peerUid,
    required String messageId,
  }) async {}

  @override
  Future<void> hideThread({
    required String currentUid,
    required String peerUid,
  }) async {}

  @override
  Future<void> markThreadRead({
    required String currentUid,
    required String peerUid,
  }) async {}

  @override
  Future<void> updateThreadSettings({
    required String currentUid,
    required String peerUid,
    required int slowmodeSeconds,
    required int retentionSeconds,
  }) async {}

  @override
  Future<void> togglePinMessage({
    required String currentUid,
    required String peerUid,
    ChatMessageRecord? message,
  }) async {}

  @override
  Future<int> purgeExpiredMessages({
    required String currentUid,
    required String peerUid,
  }) async => 0;

  @override
  Stream<ChatTypingRecord?> watchTyping({
    required String currentUid,
    required String peerUid,
  }) => _typing.stream;

  @override
  Future<void> setTyping({
    required String currentUid,
    required String peerUid,
    required bool isTyping,
  }) async {}
}

class _FakeFriendsRepo implements FriendsDataSource {
  final List<String> sentUids = <String>[];
  final List<String> cancelledUids = <String>[];
  final List<String> acceptedUids = <String>[];
  final List<String> declinedUids = <String>[];
  final List<String> removedUids = <String>[];
  final List<String> blockedUids = <String>[];
  final List<String> unblockedUids = <String>[];

  @override
  void clearCache() {}

  @override
  Future<FriendsSnapshot> loadOverview(
    String uid, {
    bool forceRefresh = false,
  }) async => const FriendsSnapshot();

  @override
  Future<int> loadIncomingCount(String uid) async => 0;

  @override
  Future<FriendPerson?> searchByUsername({
    required String currentUid,
    required String rawTag,
  }) async => null;

  @override
  Future<void> sendRequest({
    required String currentUid,
    required String targetUid,
  }) async {
    sentUids.add(targetUid);
  }

  @override
  Future<void> acceptRequest({
    required String currentUid,
    required String targetUid,
  }) async {
    acceptedUids.add(targetUid);
  }

  @override
  Future<void> declineRequest({
    required String currentUid,
    required String targetUid,
  }) async {
    declinedUids.add(targetUid);
  }

  @override
  Future<void> cancelRequest({
    required String currentUid,
    required String targetUid,
  }) async {
    cancelledUids.add(targetUid);
  }

  @override
  Future<void> removeFriend({
    required String currentUid,
    required String targetUid,
  }) async {
    removedUids.add(targetUid);
  }

  @override
  Future<void> blockUser({
    required String currentUid,
    required String targetUid,
  }) async {
    blockedUids.add(targetUid);
  }

  @override
  Future<void> unblockUser({
    required String currentUid,
    required String targetUid,
  }) async {
    unblockedUids.add(targetUid);
  }
}
