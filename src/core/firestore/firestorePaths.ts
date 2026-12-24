/**
 * Canonical Firestore path contract ported from lib/core/firestore/firestore_paths.dart.
 */
export const FirestorePaths = {
  publicProfiles: 'publicProfiles',
  privateUsers: 'privateUsers',
  usernameReservations: 'usernameReservations',
  friendships: 'friendships',
  directConversations: 'directConversations',
  groups: 'groups',
  servers: 'servers',
  reports: 'reports',
  users: 'users',

  publicProfile: (uid: string) => `publicProfiles/${uid}`,
  privateUser: (uid: string) => `privateUsers/${uid}`,
  usernameReservation: (normalizedUsername: string) =>
    `usernameReservations/${normalizedUsername}`,

  friendship: (uidA: string, uidB: string) => {
    const pair = FirestorePaths.canonicalPairUids(uidA, uidB);
    return `friendships/${pair[0]}/relationships/${pair[1]}`;
  },

  directConversation: (uidA: string, uidB: string) => {
    const pair = FirestorePaths.canonicalPairUids(uidA, uidB);
    return `directConversations/${pair[0]}/threads/${pair[1]}`;
  },

  group: (groupId: string) => `groups/${groupId}`,
  groupMember: (groupId: string, uid: string) => `groups/${groupId}/members/${uid}`,
  groupMessage: (groupId: string, messageId: string) =>
    `groups/${groupId}/messages/${messageId}`,

  server: (serverId: string) => `servers/${serverId}`,
  serverMember: (serverId: string, uid: string) => `servers/${serverId}/members/${uid}`,
  serverRole: (serverId: string, roleId: string) => `servers/${serverId}/roles/${roleId}`,
  serverChannel: (serverId: string, channelId: string) =>
    `servers/${serverId}/channels/${channelId}`,
  serverMessage: (serverId: string, channelId: string, messageId: string) =>
    `servers/${serverId}/channels/${channelId}/messages/${messageId}`,
  serverInvite: (serverId: string, inviteId: string) =>
    `servers/${serverId}/invites/${inviteId}`,

  blockedUser: (ownerUid: string, blockedUid: string) =>
    `users/${ownerUid}/blockedUsers/${blockedUid}`,
  notificationToken: (uid: string, tokenId: string) =>
    `users/${uid}/notificationTokens/${tokenId}`,
  report: (reportId: string) => `reports/${reportId}`,

  canonicalPairUids: (uidA: string, uidB: string): [string, string] => {
    if (!uidA || !uidB || uidA === uidB) {
      throw new Error('A pair requires two distinct, non-empty UIDs.');
    }
    return uidA < uidB ? [uidA, uidB] : [uidB, uidA];
  },
} as const;
