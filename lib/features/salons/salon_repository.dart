import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';

import '../../core/firestore/firestore_paths.dart';
import 'salon_model.dart';

abstract interface class SalonDataSource {
  Stream<List<SalonRecord>> watchServerSalons(String serverId);

  Stream<SalonRecord?> watchSalon({
    required String serverId,
    required String salonId,
  });

  Future<SalonRecord> createSalon({
    required String serverId,
    required String ownerUid,
    required String name,
    SalonVenueType venueType = SalonVenueType.cinema,
  });

  Future<void> joinSalon({
    required String serverId,
    required String salonId,
    required String uid,
    required String characterKey,
  });

  Future<void> leaveSalon({
    required String serverId,
    required String salonId,
    required String uid,
  });

  Future<void> claimSeat({
    required String serverId,
    required String salonId,
    required String uid,
    required int seatIndex,
  });

  Future<void> releaseSeat({
    required String serverId,
    required String salonId,
    required String uid,
  });

  Future<void> updateCinemaPlayback({
    required String serverId,
    required String salonId,
    required String videoId,
    required bool isPlaying,
    required double positionSec,
  });

  Future<void> updateLighting({
    required String serverId,
    required String salonId,
    required bool lightsOn,
    required String lightColor,
    required double lightBrightness,
  });

  Future<void> deleteSalon({
    required String serverId,
    required String salonId,
  });

  Stream<List<SalonAvatarState>> watchAvatars(String salonId);

  Future<void> registerAvatarDisconnectCleanup({
    required String salonId,
    required String uid,
  });

  Future<void> updateMyAvatar({
    required String salonId,
    required SalonAvatarState state,
  });

  Future<void> sendHeartbeat({
    required String serverId,
    required String salonId,
    required String uid,
    int? serverTimeOffsetMs,
  });

  Future<void> evictStaleMember({
    required String serverId,
    required String salonId,
    required String actorUid,
    required String staleUid,
    int? serverTimeOffsetMs,
  });

  Stream<int> watchServerTimeOffsetMs();

  Future<void> removeMyAvatar({
    required String salonId,
    required String uid,
  });
}

class FirebaseSalonRepository implements SalonDataSource {
  FirebaseSalonRepository({
    FirebaseFirestore? firestore,
    FirebaseDatabase? database,
  }) : _firestoreOverride = firestore,
       _databaseOverride = database;

  static const String _envDatabaseUrl = String.fromEnvironment(
    'FIREBASE_DATABASE_URL',
  );

  final FirebaseFirestore? _firestoreOverride;
  final FirebaseDatabase? _databaseOverride;

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  static String resolveDatabaseUrl(FirebaseApp app) {
    final envUrl = _envDatabaseUrl.trim();
    if (envUrl.isNotEmpty) return envUrl;
    final configured = app.options.databaseURL?.trim();
    if (configured != null && configured.isNotEmpty) return configured;
    return 'https://${app.options.projectId}-default-rtdb.firebaseio.com';
  }

  static Future<void> bestEffortDeleteRtdbSalon(String salonId) async {
    try {
      final app = Firebase.app();
      final db = FirebaseDatabase.instanceFor(
        app: app,
        databaseURL: resolveDatabaseUrl(app),
      );
      await db.ref('salons/$salonId').remove().timeout(const Duration(seconds: 3));
    } catch (_) {}
  }

  FirebaseDatabase get _database {
    final override = _databaseOverride;
    if (override != null) return override;
    final app = Firebase.app();
    return FirebaseDatabase.instanceFor(
      app: app,
      databaseURL: resolveDatabaseUrl(app),
    );
  }

  CollectionReference<Map<String, dynamic>> _salonsCol(String serverId) =>
      _firestore.collection(FirestorePaths.serverSalons(serverId));

  DocumentReference<Map<String, dynamic>> _salonDoc(
    String serverId,
    String salonId,
  ) => _firestore.doc(FirestorePaths.serverSalon(serverId, salonId));

  DatabaseReference _avatarsRef(String salonId) =>
      _database.ref('salons/$salonId/avatars');

  DatabaseReference _avatarRef(String salonId, String uid) =>
      _database.ref('salons/$salonId/avatars/$uid');

  @override
  Stream<List<SalonRecord>> watchServerSalons(String serverId) =>
      _salonsCol(serverId).snapshots().map((snapshot) {
        final salons = snapshot.docs
            .map((doc) => SalonRecord.fromSnapshot(doc, serverId: serverId))
            .whereType<SalonRecord>()
            .toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        return salons;
      });

  @override
  Stream<SalonRecord?> watchSalon({
    required String serverId,
    required String salonId,
  }) => _salonDoc(serverId, salonId).snapshots().map(
    (snapshot) => SalonRecord.fromSnapshot(snapshot, serverId: serverId),
  );

  @override
  Future<SalonRecord> createSalon({
    required String serverId,
    required String ownerUid,
    required String name,
    SalonVenueType venueType = SalonVenueType.cinema,
  }) async {
    final cleanName = name.trim();
    if (cleanName.length < SalonLimits.minNameLength ||
        cleanName.length > SalonLimits.maxNameLength) {
      throw const SalonOperationException(
        'Salon adı 2 ile 40 karakter arasında olmalıdır.',
      );
    }

    try {
      final existing = await _salonsCol(serverId).get();
      if (existing.docs.length >= SalonLimits.maxSalonsPerServer) {
        throw const SalonOperationException(
          'Bir sunucuda en fazla 5 salon oluşturulabilir.',
          code: 'salon-limit-exceeded',
        );
      }

      final docRef = _salonsCol(serverId).doc();
      await docRef.set(<String, Object?>{
        'name': cleanName,
        'venueType': venueType.firestoreValue,
        'ownerUid': ownerUid,
        'activeUids': const <String>[],
        'seatOwners': const <String, String>{},
        'characterOwners': const <String, String>{},
        'memberHeartbeats': const <String, int>{},
        'videoId': '',
        'isPlaying': false,
        'positionSec': 0.0,
        'videoSeq': 0,
        'lightsOn': true,
        'lightColor': SalonLightColorCatalog.defaultColorHex,
        'lightBrightness': SalonLightColorCatalog.defaultBrightness,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      final snap = await docRef.get();
      final created = SalonRecord.fromSnapshot(snap, serverId: serverId);
      if (created != null) return created;
      return SalonRecord(
        id: docRef.id,
        serverId: serverId,
        name: cleanName,
        venueType: venueType,
        ownerUid: ownerUid,
      );
    } on SalonOperationException {
      rethrow;
    } on FirebaseException catch (error) {
      throw SalonOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> joinSalon({
    required String serverId,
    required String salonId,
    required String uid,
    required String characterKey,
  }) async {
    final normalizedChar = SalonCharacterCatalog.resolve(characterKey).key;
    final docRef = _salonDoc(serverId, salonId);
    try {
      await _firestore
          .runTransaction((tx) async {
            final snap = await tx.get(docRef);
            final salon = SalonRecord.fromSnapshot(snap, serverId: serverId);
            if (salon == null) {
              throw const SalonOperationException(
                'Salon bulunamadı.',
                code: 'not-found',
              );
            }
            final alreadyInside = salon.activeUids.contains(uid);
            if (!alreadyInside &&
                salon.activeUids.length >= SalonLimits.maxOccupancy) {
              throw const SalonOperationException(
                'Salon dolu (5/5). Daha sonra tekrar deneyin.',
                code: 'salon-full',
              );
            }
            final currentCharOwner = salon.characterOwner(normalizedChar);
            if (currentCharOwner != null && currentCharOwner != uid) {
              throw const SalonOperationException(
                'Bu karakter başka bir oyuncu tarafından seçilmiş. Lütfen başka bir karakter seçin.',
                code: 'character-taken',
              );
            }

            final updatedUids = alreadyInside
                ? salon.activeUids
                : <String>[...salon.activeUids, uid];
            final updatedChars = Map<String, Object?>.from(
              salon.characterOwners,
            );
            var changedChars = false;
            for (final key in salon.characterOwners.keys) {
              if (salon.characterOwners[key] == uid && key != normalizedChar) {
                updatedChars[key] = null;
                changedChars = true;
              }
            }
            if (currentCharOwner != uid) {
              updatedChars[normalizedChar] = uid;
              changedChars = true;
            }

            if (alreadyInside && !changedChars) {
              return;
            }
            final updatedBeats = Map<String, Object?>.from(
              salon.memberHeartbeats,
            );
            updatedBeats[uid] = DateTime.now().millisecondsSinceEpoch;
            tx.update(docRef, <String, Object?>{
              'activeUids': updatedUids,
              'characterOwners': updatedChars,
              'memberHeartbeats': updatedBeats,
              'updatedAt': FieldValue.serverTimestamp(),
            });
          })
          .timeout(const Duration(seconds: 10));
    } on TimeoutException {
      throw const SalonOperationException(
        'Salona bağlanırken zaman aşımı oluştu. İnternet bağlantınızı kontrol edip tekrar deneyin.',
        code: 'timeout',
      );
    } on SalonOperationException {
      rethrow;
    } on FirebaseException catch (error) {
      throw SalonOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> leaveSalon({
    required String serverId,
    required String salonId,
    required String uid,
  }) async {
    final docRef = _salonDoc(serverId, salonId);
    try {
      await _firestore
          .runTransaction((tx) async {
            final snap = await tx.get(docRef);
            final salon = SalonRecord.fromSnapshot(snap, serverId: serverId);
            if (salon == null) return;

            final updatedUids = salon.activeUids
                .where((id) => id != uid)
                .toList(growable: false);
            final updatedSeats = Map<String, Object?>.from(salon.seatOwners);
            var changedSeats = false;
            for (final key in salon.seatOwners.keys) {
              if (salon.seatOwners[key] == uid) {
                updatedSeats[key] = null;
                changedSeats = true;
              }
            }
            final updatedChars = Map<String, Object?>.from(
              salon.characterOwners,
            );
            var changedChars = false;
            for (final key in salon.characterOwners.keys) {
              if (salon.characterOwners[key] == uid) {
                updatedChars[key] = null;
                changedChars = true;
              }
            }
            final updatedBeats = Map<String, Object?>.from(
              salon.memberHeartbeats,
            );
            final changedBeats = updatedBeats.remove(uid) != null;
            if (updatedUids.length == salon.activeUids.length &&
                !changedSeats &&
                !changedChars &&
                !changedBeats) {
              return;
            }
            tx.update(docRef, <String, Object?>{
              'activeUids': updatedUids,
              'seatOwners': updatedSeats,
              'characterOwners': updatedChars,
              'memberHeartbeats': updatedBeats,
              'updatedAt': FieldValue.serverTimestamp(),
            });
          })
          .timeout(const Duration(seconds: 6));
    } on TimeoutException {
      // Best-effort cleanup on exit should never trap the user.
    } on FirebaseException catch (error) {
      throw SalonOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> claimSeat({
    required String serverId,
    required String salonId,
    required String uid,
    required int seatIndex,
  }) async {
    if (seatIndex < 0 || seatIndex >= SalonLimits.seatCount) {
      throw const SalonOperationException('Geçersiz koltuk numarası.');
    }
    final docRef = _salonDoc(serverId, salonId);
    try {
      await _firestore.runTransaction((tx) async {
        final snap = await tx.get(docRef);
        final salon = SalonRecord.fromSnapshot(snap, serverId: serverId);
        if (salon == null) {
          throw const SalonOperationException(
            'Salon bulunamadı.',
            code: 'not-found',
          );
        }
        if (!salon.activeUids.contains(uid)) {
          throw const SalonOperationException(
            'Koltuk almak için önce salonda olmalısınız.',
            code: 'not-in-salon',
          );
        }
        final currentHolder = salon.seatOwner(seatIndex);
        if (currentHolder != null && currentHolder != uid) {
          throw const SalonOperationException(
            'Bu koltuk şu an başka bir üyede.',
            code: 'seat-occupied',
          );
        }
        if (currentHolder == uid) return;

        final updatedSeats = Map<String, Object?>.from(salon.seatOwners);
        for (final key in salon.seatOwners.keys) {
          if (salon.seatOwners[key] == uid) {
            updatedSeats[key] = null;
          }
        }
        updatedSeats['$seatIndex'] = uid;

        tx.update(docRef, <String, Object?>{
          'seatOwners': updatedSeats,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });
    } on SalonOperationException {
      rethrow;
    } on FirebaseException catch (error) {
      throw SalonOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> releaseSeat({
    required String serverId,
    required String salonId,
    required String uid,
  }) async {
    final docRef = _salonDoc(serverId, salonId);
    try {
      await _firestore.runTransaction((tx) async {
        final snap = await tx.get(docRef);
        final salon = SalonRecord.fromSnapshot(snap, serverId: serverId);
        if (salon == null) return;

        final updatedSeats = Map<String, Object?>.from(salon.seatOwners);
        var changed = false;
        for (final key in salon.seatOwners.keys) {
          if (salon.seatOwners[key] == uid) {
            updatedSeats[key] = null;
            changed = true;
          }
        }
        if (!changed) return;

        tx.update(docRef, <String, Object?>{
          'seatOwners': updatedSeats,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });
    } on FirebaseException catch (error) {
      throw SalonOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> updateCinemaPlayback({
    required String serverId,
    required String salonId,
    required String videoId,
    required bool isPlaying,
    required double positionSec,
  }) async {
    try {
      await _salonDoc(serverId, salonId).update(<String, Object?>{
        'videoId': videoId.trim(),
        'isPlaying': isPlaying,
        'positionSec': positionSec < 0 ? 0.0 : positionSec,
        'videoSeq': FieldValue.increment(1),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (error) {
      throw SalonOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> updateLighting({
    required String serverId,
    required String salonId,
    required bool lightsOn,
    required String lightColor,
    required double lightBrightness,
  }) async {
    final normalizedHex = SalonLightColorCatalog.normalizeHex(lightColor);
    final clampedBrightness = lightBrightness.clamp(
      SalonLightColorCatalog.minBrightness,
      SalonLightColorCatalog.maxBrightness,
    );
    try {
      await _salonDoc(serverId, salonId).update(<String, Object?>{
        'lightsOn': lightsOn,
        'lightColor': normalizedHex,
        'lightBrightness': clampedBrightness,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (error) {
      throw SalonOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> deleteSalon({
    required String serverId,
    required String salonId,
  }) async {
    try {
      await _salonDoc(serverId, salonId).delete();
      await _database
          .ref('salons/$salonId')
          .remove()
          .timeout(const Duration(seconds: 3))
          .catchError((_) {});
    } on FirebaseException catch (error) {
      throw SalonOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> sendHeartbeat({
    required String serverId,
    required String salonId,
    required String uid,
    int? serverTimeOffsetMs,
  }) async {
    final nowMs =
        DateTime.now().millisecondsSinceEpoch + (serverTimeOffsetMs ?? 0);
    try {
      await _salonDoc(serverId, salonId)
          .update(<String, Object?>{
            'memberHeartbeats.$uid': nowMs,
            'updatedAt': FieldValue.serverTimestamp(),
          })
          .timeout(const Duration(seconds: 6));
    } catch (_) {}
  }

  @override
  Future<void> evictStaleMember({
    required String serverId,
    required String salonId,
    required String actorUid,
    required String staleUid,
    int? serverTimeOffsetMs,
  }) async {
    if (staleUid == actorUid) return;
    final docRef = _salonDoc(serverId, salonId);
    final nowMs =
        DateTime.now().millisecondsSinceEpoch + (serverTimeOffsetMs ?? 0);
    try {
      await _firestore
          .runTransaction((tx) async {
            final snap = await tx.get(docRef);
            final salon = SalonRecord.fromSnapshot(snap, serverId: serverId);
            if (salon == null) return;
            if (!salon.isMemberStale(staleUid, nowMs)) return;

            final updatedUids = salon.activeUids
                .where((id) => id != staleUid)
                .toList(growable: false);
            final updatedSeats = Map<String, Object?>.from(salon.seatOwners);
            for (final key in salon.seatOwners.keys) {
              if (salon.seatOwners[key] == staleUid) {
                updatedSeats[key] = null;
              }
            }
            final updatedChars = Map<String, Object?>.from(
              salon.characterOwners,
            );
            for (final key in salon.characterOwners.keys) {
              if (salon.characterOwners[key] == staleUid) {
                updatedChars[key] = null;
              }
            }
            final updatedBeats = Map<String, Object?>.from(
              salon.memberHeartbeats,
            );
            updatedBeats.remove(staleUid);
            updatedBeats[actorUid] = nowMs;

            tx.update(docRef, <String, Object?>{
              'activeUids': updatedUids,
              'seatOwners': updatedSeats,
              'characterOwners': updatedChars,
              'memberHeartbeats': updatedBeats,
              'updatedAt': FieldValue.serverTimestamp(),
            });
          })
          .timeout(const Duration(seconds: 6));
      await Future.wait<void>(<Future<void>>[
        _database
            .ref('salons/$salonId/avatars/$staleUid')
            .remove()
            .timeout(const Duration(seconds: 2))
            .catchError((_) {}),
        _database
            .ref('salons/$salonId/voiceParticipants/$staleUid')
            .remove()
            .timeout(const Duration(seconds: 2))
            .catchError((_) {}),
      ]);
    } catch (_) {}
  }

  @override
  Stream<int> watchServerTimeOffsetMs() {
    try {
      return _database.ref('.info/serverTimeOffset').onValue.map((event) {
        final raw = event.snapshot.value;
        return raw is num ? raw.toInt() : 0;
      });
    } catch (_) {
      return Stream<int>.value(0);
    }
  }

  @override
  Stream<List<SalonAvatarState>> watchAvatars(String salonId) =>
      _avatarsRef(salonId).onValue.map((event) {
        final raw = event.snapshot.value;
        if (raw is! Map) return const <SalonAvatarState>[];
        final list = <SalonAvatarState>[];
        raw.forEach((uidKey, value) {
          if (uidKey is String && value is Map) {
            final parsed = SalonAvatarState.fromRtdbMap(uidKey, value);
            if (parsed != null) list.add(parsed);
          }
        });
        return list;
      });

  @override
  Future<void> registerAvatarDisconnectCleanup({
    required String salonId,
    required String uid,
  }) async {
    try {
      await _avatarRef(salonId, uid)
          .onDisconnect()
          .remove()
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  @override
  Future<void> updateMyAvatar({
    required String salonId,
    required SalonAvatarState state,
  }) async {
    try {
      await _avatarRef(salonId, state.uid)
          .set(<String, Object?>{
            'x': state.x,
            'z': state.z,
            'rotY': state.rotY,
            'animState': state.animState,
            'characterKey': state.characterKey,
            'seatIndex': state.seatIndex,
            'displayName': state.displayName,
            'updatedAt': ServerValue.timestamp,
          })
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  @override
  Future<void> removeMyAvatar({
    required String salonId,
    required String uid,
  }) async {
    try {
      await _avatarRef(salonId, uid)
          .remove()
          .timeout(const Duration(seconds: 3));
    } catch (_) {}
  }

  String _friendlyError(FirebaseException error) {
    final base = switch (error.code) {
      'permission-denied' => 'Bu salon işlemi için yetkiniz bulunmuyor.',
      'not-found' => 'Salon bulunamadı.',
      'unavailable' ||
      'deadline-exceeded' => 'Bağlantı sorunu oluştu. Lütfen tekrar deneyin.',
      _ => 'Salon işlemi tamamlanamadı.',
    };
    return '$base (Kod: ${error.code})';
  }
}
