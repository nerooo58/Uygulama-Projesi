import 'package:cloud_firestore/cloud_firestore.dart';

import '../firestore/firestore_paths.dart';

abstract final class PhotoQuotaLimits {
  static const int dailyLimit = 15;
  static const Duration chatPhotoLifetime = Duration(hours: 24);
}

class PhotoQuotaException implements Exception {
  const PhotoQuotaException(this.message, {this.code});

  final String message;
  final String? code;

  String get diagnosticMessage {
    final trimmed = code?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return message;
    }
    if (message.contains('(Kod:')) {
      return message;
    }
    return '$message (Kod: $trimmed)';
  }

  @override
  String toString() => diagnosticMessage;
}

class PhotoQuotaState {
  const PhotoQuotaState({
    required this.dateKey,
    required this.usedCount,
    this.dailyLimit = PhotoQuotaLimits.dailyLimit,
  });

  final String dateKey;
  final int usedCount;
  final int dailyLimit;

  int get remaining => (dailyLimit - usedCount).clamp(0, dailyLimit);
  bool get isExhausted => usedCount >= dailyLimit;

  static String formatDateKey(DateTime dt) {
    final local = dt.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }
}

abstract interface class PhotoQuotaDataSource {
  Future<PhotoQuotaState> getTodayQuota(String uid);

  Future<PhotoQuotaState> consumeQuotaSlot(String uid);
}

class PhotoQuotaRepository implements PhotoQuotaDataSource {
  PhotoQuotaRepository({
    FirebaseFirestore? firestore,
    DateTime Function()? nowProvider,
  }) : _firestoreOverride = firestore,
       _nowProvider = nowProvider ?? DateTime.now;

  final FirebaseFirestore? _firestoreOverride;
  final DateTime Function() _nowProvider;

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  DocumentReference<Map<String, dynamic>> _docRef(String uid) =>
      _firestore.doc(FirestorePaths.photoQuotaDoc(uid));

  @override
  Future<PhotoQuotaState> getTodayQuota(String uid) async {
    final todayKey = PhotoQuotaState.formatDateKey(_nowProvider());
    try {
      final snap = await _docRef(uid).get();
      final data = snap.data();
      if (!snap.exists || data == null) {
        return PhotoQuotaState(dateKey: todayKey, usedCount: 0);
      }
      final storedDate = data['dateKey'];
      final rawCount = data['count'];
      if (storedDate != todayKey || rawCount is! int || rawCount < 0) {
        return PhotoQuotaState(dateKey: todayKey, usedCount: 0);
      }
      return PhotoQuotaState(
        dateKey: todayKey,
        usedCount: rawCount.clamp(0, PhotoQuotaLimits.dailyLimit),
      );
    } on FirebaseException catch (error) {
      throw PhotoQuotaException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<PhotoQuotaState> consumeQuotaSlot(String uid) async {
    final todayKey = PhotoQuotaState.formatDateKey(_nowProvider());
    final ref = _docRef(uid);
    try {
      return await _firestore.runTransaction((tx) async {
        final snap = await tx.get(ref);
        final data = snap.data();
        final currentCount =
            (snap.exists &&
                data != null &&
                data['dateKey'] == todayKey &&
                data['count'] is int)
            ? data['count'] as int
            : 0;

        if (currentCount >= PhotoQuotaLimits.dailyLimit) {
          throw const PhotoQuotaException(
            'Günlük 15 fotoğraf hakkınız doldu.',
            code: 'daily-quota-exceeded',
          );
        }

        final nextCount = currentCount + 1;
        tx.set(ref, <String, Object?>{
          'uid': uid,
          'dateKey': todayKey,
          'count': nextCount,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        return PhotoQuotaState(dateKey: todayKey, usedCount: nextCount);
      });
    } on PhotoQuotaException {
      rethrow;
    } on FirebaseException catch (error) {
      throw PhotoQuotaException(_friendlyError(error), code: error.code);
    }
  }

  String _friendlyError(FirebaseException error) {
    if (error.code == 'permission-denied') {
      return 'Günlük 15 fotoğraf hakkınız doldu veya izin reddedildi.';
    }
    return 'Fotoğraf kotası güncellenemedi. Lütfen tekrar deneyin.';
  }
}
