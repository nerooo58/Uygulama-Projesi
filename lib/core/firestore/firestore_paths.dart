/// Canonical Firestore path contract shared by future repositories/services.
///
/// This file intentionally contains no reads, writes, listeners, or UI behavior.
abstract final class FirestorePaths {
  static const publicProfiles = 'publicProfiles';
  static const privateUsers = 'privateUsers';
  static const usernameReservations = 'usernameReservations';
  static const friendships = 'friendships';
  static const directConversations = 'directConversations';
  static const presence = 'presence';
  static const groups = 'groups';
  static const servers = 'servers';
  static const serverInvites = 'serverInvites';
  static const reports = 'reports';
  static const users = 'users';
  static const calls = 'calls';
  static const photoQuota = 'photoQuota';

  static String photoQuotaDoc(String uid) => '$photoQuota/$uid';
  static String publicProfile(String uid) => '$publicProfiles/$uid';
  static String privateUser(String uid) => '$privateUsers/$uid';
  static String presenceDoc(String uid) => '$presence/$uid';
  static String usernameReservation(String normalizedUsername) =>
      '$usernameReservations/$normalizedUsername';
  static String friendship(String uidA, String uidB) {
    final pair = canonicalPairUids(uidA, uidB);
    return '$friendships/${pair[0]}/relationships/${pair[1]}';
  }

  static String directConversation(String uidA, String uidB) {
    final pair = canonicalPairUids(uidA, uidB);
    return '$directConversations/${pair[0]}/threads/${pair[1]}';
  }

  static String directConversationMessage(
    String uidA,
    String uidB,
    String messageId,
  ) => '${directConversation(uidA, uidB)}/messages/$messageId';

  static String directConversationTyping(String uidA, String uidB) =>
      '${directConversation(uidA, uidB)}/typing';

  static String directConversationTypingDoc(
    String uidA,
    String uidB,
    String typingUid,
  ) => '${directConversationTyping(uidA, uidB)}/$typingUid';

  static String group(String groupId) => '$groups/$groupId';
  static String groupMember(String groupId, String uid) =>
      '${group(groupId)}/members/$uid';
  static String groupMessage(String groupId, String messageId) =>
      '${group(groupId)}/messages/$messageId';

  static String server(String serverId) => '$servers/$serverId';
  static String serverMember(String serverId, String uid) =>
      '${server(serverId)}/members/$uid';
  static String serverRole(String serverId, String roleId) =>
      '${server(serverId)}/roles/$roleId';
  static String serverChannel(String serverId, String channelId) =>
      '${server(serverId)}/channels/$channelId';
  static String serverSalons(String serverId) => '${server(serverId)}/salons';
  static String serverSalon(String serverId, String salonId) =>
      '${serverSalons(serverId)}/$salonId';
  static String serverSalonAvatars(String serverId, String salonId) =>
      '${serverSalon(serverId, salonId)}/avatars';
  static String serverSalonAvatar(
    String serverId,
    String salonId,
    String uid,
  ) => '${serverSalonAvatars(serverId, salonId)}/$uid';
  static String serverSalonLogs(String serverId, String salonId) =>
      '${serverSalon(serverId, salonId)}/logs';
  static String serverSalonLog(
    String serverId,
    String salonId,
    String logId,
  ) => '${serverSalonLogs(serverId, salonId)}/$logId';
  static String serverSalonVoiceParticipants(
    String serverId,
    String salonId,
  ) => '${serverSalon(serverId, salonId)}/voiceParticipants';
  static String serverSalonVoiceParticipant(
    String serverId,
    String salonId,
    String uid,
  ) => '${serverSalonVoiceParticipants(serverId, salonId)}/$uid';
  static String serverSalonVoiceSignals(
    String serverId,
    String salonId,
  ) => '${serverSalon(serverId, salonId)}/voiceSignals';
  static String serverSalonVoiceSignal(
    String serverId,
    String salonId,
    String signalId,
  ) => '${serverSalonVoiceSignals(serverId, salonId)}/$signalId';
  static String serverChannelVoiceParticipants(
    String serverId,
    String channelId,
  ) => '${serverChannel(serverId, channelId)}/voiceParticipants';
  static String serverChannelVoiceParticipant(
    String serverId,
    String channelId,
    String uid,
  ) => '${serverChannelVoiceParticipants(serverId, channelId)}/$uid';
  static String serverChannelVoiceSignals(
    String serverId,
    String channelId,
  ) => '${serverChannel(serverId, channelId)}/voiceSignals';
  static String serverChannelVoiceSignal(
    String serverId,
    String channelId,
    String signalId,
  ) => '${serverChannelVoiceSignals(serverId, channelId)}/$signalId';
  static String serverMessage(
    String serverId,
    String channelId,
    String messageId,
  ) => '${serverChannel(serverId, channelId)}/messages/$messageId';
  static String serverInvite(String serverId, String inviteId) =>
      '${server(serverId)}/invites/$inviteId';
  static String publicServerInvite(String code) => '$serverInvites/$code';
  static String userServerQuota(String uid) => '$users/$uid/serverQuota/summary';

  static String blockedUser(String ownerUid, String blockedUid) =>
      '$users/$ownerUid/blockedUsers/$blockedUid';
  static String notificationToken(String uid, String tokenId) =>
      '$users/$uid/notificationTokens/$tokenId';
  static String report(String reportId) => '$reports/$reportId';
  static String callDoc(String callId) => '$calls/$callId';
  static String callCallerCandidates(String callId) =>
      '${callDoc(callId)}/callerCandidates';
  static String callCalleeCandidates(String callId) =>
      '${callDoc(callId)}/calleeCandidates';

  /// Sorts two distinct, non-empty Firebase UIDs for a canonical pair path.
  /// Security Rules enforce the same ordering on the first/second UID segments,
  /// so clients cannot create a second record by reversing the pair.
  static List<String> canonicalPairUids(String uidA, String uidB) {
    if (uidA.isEmpty || uidB.isEmpty || uidA == uidB) {
      throw ArgumentError('A pair requires two distinct, non-empty UIDs.');
    }
    return [uidA, uidB]..sort();
  }
}
