# ENANO Firestore data contract

This document defines the client-facing Firestore paths and the local security boundary. It does not create a database, seed production data, deploy rules/indexes, or add any read/write behavior to the app UI. The app's current Firebase Authentication and verified-email gate remain unchanged.

## Identity and shared rules

Every user-owned document carries the Firebase Authentication UID in its path and, where applicable, in a `uid`, `ownerUid`, `senderUid`, `requesterUid`, `recipientUid`, `reporterUid`, or `createdByUid` field. Client access requires a signed-in user whose ID token has `email_verified == true`. Private ownership checks compare the token UID to the UID in the path or stored document. Unmatched paths are denied.

Use Firestore server timestamps for creation and mutable activity fields; rules check writes against `request.time`. Document shapes are allow-listed. Avoid putting email, notification tokens, moderation notes, or other private fields in public profiles. No client write can assign a report status, manufacture a verified identity, or change an immutable owner/sender field.

## Collections

| Path | Purpose and client access |
| --- | --- |
| `/publicProfiles/{uid}` | Verified users may read public profile fields. Only the matching UID may create/update its `displayName` and optional `photoUrl`; UID and `createdAt` are immutable. |
| `/privateUsers/{uid}` | Only the verified owner may read/write their `email` and optional `locale`. Email must match the authenticated token. Listing and deletion are denied. |
| `/friendships/{firstUid}/relationships/{secondUid}` | One canonical relationship per UID pair. Rules require `firstUid < secondUid` and `memberUids == [firstUid, secondUid]`, so a reversed or arbitrary duplicate path is rejected. Only participants can read. The requester creates `pending`; only the recipient may accept/decline, and only the requester may cancel. There is no client delete. |
| `/directConversations/{firstUid}/threads/{secondUid}` | One canonical immutable two-member conversation per UID pair, with the same enforced sorted path convention. Only those two verified UIDs can read it. |
| `/directConversations/{firstUid}/threads/{secondUid}/messages/{messageId}` | Participant-only text messages. `senderUid` must match the caller. The sender may edit their text or delete their own message. A block in either direction prevents creating a conversation or sending a new message. Existing history remains readable to participants. |
| `/groups/{groupId}` | Group metadata and `ownerUid`. Reads require membership. Group creation is an atomic batch with an owner membership document, checked via `getAfter`. |
| `/groups/{groupId}/members/{uid}` | Canonical group membership with `uid`, `role` (`owner`, `admin`, `member`), and `joinedAt`. Members may read group membership; users may query only membership documents whose `uid` is their own. Owners/admins may add members; only an owner may grant/change admin status. An owner cannot be removed through client rules. |
| `/groups/{groupId}/messages/{messageId}` | Member-only text messages. Sender UID must match the caller. A sender or group owner/admin may edit/delete messages. |
| `/servers/{serverId}` | Server metadata and `ownerUid`. Reads require server membership. Creation is atomic with the owner's membership record. |
| `/servers/{serverId}/members/{uid}` | Canonical server membership (`uid`, `roleId`, `joinedAt`). Members can read membership records; a collection-group query constrained by `uid == currentUid` lists only the caller's own memberships. Only a server owner or a role with `manageMembers` can add members; only the owner changes role assignments. A non-owner with `manageMembers` may assign only basic roles whose permissions are limited to `viewChannels` and `sendMessages`. |
| `/servers/{serverId}/roles/{roleId}` | Owner-managed named role and allow-listed permissions: `viewChannels`, `sendMessages`, `manageChannels`, `manageMembers`, `manageRoles`, `manageMessages`, and `manageInvites`. Owners have all permissions implicitly; custom role documents may grant only the listed capabilities. Only owners can create/update/delete custom roles. |
| `/servers/{serverId}/channels/{channelId}` | Server-member channel metadata. `viewChannels` is required to read; `manageChannels` is required to create/update/delete. |
| `/servers/{serverId}/channels/{channelId}/messages/{messageId}` | Messages require `viewChannels`; sending additionally requires `sendMessages`. Sender UID must match. Senders or members with `manageMessages` may edit/delete. |
| `/servers/{serverId}/invites/{inviteId}` | Manager-only invitation metadata, including a `codeHash`, target non-owner `roleId`, expiry, use limit/count, revocation flag, creator UID, and creation timestamp. Only users with `manageInvites` can read/write invites. Client invite redemption is deliberately not enabled until a trusted, atomic acceptance flow exists. |
| `/users/{uid}/blockedUsers/{blockedUid}` | Owner-only block record. A user cannot block their own UID. Either direction blocks new friendship requests, direct conversations, and DM messages. |
| `/users/{uid}/notificationTokens/{tokenId}` | Owner-only Android notification token record. Tokens are private and bound to the matching UID. |
| `/reports/{reportId}` | Immutable report creation by the verified reporter, with `reporterUid`, `subjectUid`, category, details, and timestamp. Only the reporter may read it; trusted moderation access is not granted to clients. |

`FirestorePaths` in `lib/core/firestore/firestore_paths.dart` centralizes paths. It sorts two distinct UIDs into separate nested document path segments. The same ordering is checked in Security Rules, preventing a second record created by reversing the pair; the pair path itself is not treated as a secret or an authorization token.

## Query and index contracts

The supported initial queries are:

1. Accepted friendships for one user: a collection-group query on `relationships`, with `memberUids array-contains uid`, `status == accepted`, ordered by `updatedAt desc`.
2. Direct conversations for one user: a collection-group query on `threads`, with `memberUids array-contains uid`, ordered by `updatedAt desc`.
3. A user's group/server membership records: a collection-group query on `members` constrained by `uid == currentUid`.
4. Conversation, group, and channel message pages: ordered by `createdAt`; Firestore's normal single-field indexes cover these until additional filters are introduced.

The first two compound queries are declared as collection-group indexes in `firestore.indexes.json`, referenced by `firebase.json`. Any future query shape that combines additional filters/orderings must add its matching composite index and an Emulator query test before use.

## Emulator tests and operational boundary

`test/firebase_rules.test.mjs` exercises anonymous, unverified, verified owner/participant/member, and unrelated-user access. Fixtures are written only through the rules-unit-testing admin context inside the disposable `demo-mobileapp` Emulator project. It tests canonical pair paths, friendship transitions, participant-only DM access and blocking, atomic group/server creation, group/server permissions including privilege escalation denial, invite visibility, reports, notification tokens, collection queries, default deny, and unchanged Storage deny-all behavior. `test/firestore_paths_test.dart` checks pair-path stability and collision resistance.

Run locally with Node.js 24 and Java 25 or newer:

```sh
npm ci --ignore-scripts
npx firebase emulators:exec --project demo-mobileapp --only firestore,storage "npm test"
```

The existing GitHub Actions workflow runs these tests before Flutter analysis, tests, and debug APK build. The Emulator project ID is intentionally `demo-mobileapp`; no real Firebase project is selected. `storage.rules`, Authentication bootstrap, auth-gate, package ID, signing configuration, update mechanism, and UI remain untouched.

No Firebase Console, remote database, rules, indexes, or users were changed as part of this work. Before a future production launch, an authorized project owner will need to create/enable the Firestore database, review and deploy `firestore.rules` and `firestore.indexes.json` to the intended Firebase project, and then test the Auth/Firestore integration against that project. Those operations are intentionally deferred; this document is not a request to do them now. Invitation redemption and report moderation require a trusted backend/Cloud Functions or another server-side process before those flows are exposed.
