import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/firestore/firestore_paths.dart';
import '../../core/theme/premium_theme.dart';

/// User-facing report reasons mapped strictly to existing `firestore.rules`
/// `/reports/{reportId}` category allowlist:
/// `['spam', 'harassment', 'inappropriate', 'other']`.
enum ReportCategory {
  harassment(
    firestoreCategory: 'harassment',
    label: 'Taciz / Hakaret',
    description: 'Zorbalık, tehdit veya rahatsız edici davranışlar.',
    icon: Icons.gavel_rounded,
  ),
  spam(
    firestoreCategory: 'spam',
    label: 'Spam / Dolandırıcılık',
    description: 'İstenmeyen mesajlar, reklam veya yanıltıcı içerik.',
    icon: Icons.report_gmailerrorred_rounded,
  ),
  inappropriate(
    firestoreCategory: 'inappropriate',
    label: 'Uygunsuz Profil',
    description: 'Kurallara aykırı görünen ad, biyografi veya içerik.',
    icon: Icons.visibility_off_outlined,
  ),
  impersonation(
    firestoreCategory: 'other',
    label: 'Taklit Hesap',
    description: 'Başka bir kişiyi veya kurumu taklit etme.',
    icon: Icons.person_off_outlined,
  ),
  other(
    firestoreCategory: 'other',
    label: 'Diğer',
    description: 'Yukarıdaki kategoriler dışındaki bir sorun.',
    icon: Icons.more_horiz_rounded,
  );

  const ReportCategory({
    required this.firestoreCategory,
    required this.label,
    required this.description,
    required this.icon,
  });

  final String firestoreCategory;
  final String label;
  final String description;
  final IconData icon;

  /// Builds a guaranteed non-empty `details` string (`<= 2000` chars) to
  /// satisfy `validText(request.resource.data.details, 2000)` in `firestore.rules`
  /// even when the user leaves the optional note blank.
  String buildDetailsPayload(String rawNote) {
    final trimmed = rawNote.trim();
    final combined = trimmed.isEmpty ? label : '$label: $trimmed';
    if (combined.length <= ReportRules.maxFirestoreDetailsLength) {
      return combined;
    }
    return combined.substring(0, ReportRules.maxFirestoreDetailsLength);
  }
}

abstract final class ReportRules {
  static const int maxNoteLength = 500;
  static const int maxFirestoreDetailsLength = 2000;
}

class ReportOperationException implements Exception {
  const ReportOperationException(this.message, {this.code});

  final String message;
  final String? code;

  String get diagnosticMessage {
    final normalizedCode = code?.trim();
    if (normalizedCode == null ||
        normalizedCode.isEmpty ||
        message.contains(normalizedCode)) {
      return message;
    }
    return '$message (Kod: $normalizedCode)';
  }

  @override
  String toString() => diagnosticMessage;
}

class SubmittedReportRecord {
  const SubmittedReportRecord({
    required this.id,
    required this.subjectUid,
    required this.category,
    required this.details,
    this.createdAt,
  });

  final String id;
  final String subjectUid;
  final String category;
  final String details;
  final DateTime? createdAt;

  String get categoryLabel => switch (category) {
    'harassment' => 'Taciz / Hakaret',
    'spam' => 'Spam / Dolandırıcılık',
    'inappropriate' => 'Uygunsuz Profil',
    'other' => 'Diğer',
    _ => 'Rapor',
  };

  static SubmittedReportRecord fromSnapshot(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) => fromData(snapshot.id, snapshot.data() ?? const <String, dynamic>{});

  static SubmittedReportRecord fromData(
    String id,
    Map<String, dynamic> data,
  ) => SubmittedReportRecord(
    id: id,
    subjectUid: data['subjectUid'] as String? ?? '',
    category: data['category'] as String? ?? 'other',
    details: data['details'] as String? ?? '',
    createdAt: _dateTimeFrom(data['createdAt']),
  );

  static DateTime? _dateTimeFrom(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }
}

abstract interface class ReportDataSource {
  Future<void> submitReport({
    required String reporterUid,
    required String subjectUid,
    required ReportCategory reason,
    String note = '',
  });
}

abstract interface class SubmittedReportsDataSource {
  Future<List<SubmittedReportRecord>> loadSubmittedReports(String reporterUid);
}

class ReportRepository implements ReportDataSource, SubmittedReportsDataSource {
  ReportRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  @override
  Future<void> submitReport({
    required String reporterUid,
    required String subjectUid,
    required ReportCategory reason,
    String note = '',
  }) async {
    if (reporterUid.isEmpty || subjectUid.isEmpty) {
      throw const ReportOperationException(
        'Rapor gönderilemedi. Kullanıcı bilgisi eksik.',
        code: 'invalid-argument',
      );
    }
    if (reporterUid == subjectUid) {
      throw const ReportOperationException(
        'Kendinizi raporlayamazsınız.',
        code: 'self-report',
      );
    }

    final details = reason.buildDetailsPayload(note);
    try {
      await _firestore.collection(FirestorePaths.reports).doc().set(
        <String, Object?>{
          'reporterUid': reporterUid,
          'subjectUid': subjectUid,
          'category': reason.firestoreCategory,
          'details': details,
          'createdAt': FieldValue.serverTimestamp(),
        },
      );
    } on FirebaseException catch (error) {
      throw ReportOperationException(
        _mapFirestoreError(error.code),
        code: error.code,
      );
    } catch (error) {
      throw ReportOperationException(
        'Rapor gönderilemedi. Lütfen tekrar deneyin.',
        code: error.runtimeType.toString(),
      );
    }
  }

  @override
  Future<List<SubmittedReportRecord>> loadSubmittedReports(
    String reporterUid,
  ) async {
    if (reporterUid.isEmpty) {
      throw const ReportOperationException(
        'Rapor geçmişi yüklenemedi. Kullanıcı bilgisi eksik.',
        code: 'invalid-argument',
      );
    }

    try {
      final snapshot = await _firestore
          .collection(FirestorePaths.reports)
          .where('reporterUid', isEqualTo: reporterUid)
          .limit(50)
          .get();

      final records = snapshot.docs
          .map(SubmittedReportRecord.fromSnapshot)
          .toList(growable: false);
      records.sort((a, b) {
        final left = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final right = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return right.compareTo(left);
      });
      return records;
    } on FirebaseException catch (error) {
      throw ReportOperationException(
        _mapReportsReadError(error.code),
        code: error.code,
      );
    } catch (error) {
      throw ReportOperationException(
        'Gönderdiğiniz raporlar alınamadı. Lütfen tekrar deneyin.',
        code: error.runtimeType.toString(),
      );
    }
  }

  static String _mapFirestoreError(String code) => switch (code) {
    'permission-denied' =>
      'Rapor gönderme izni reddedildi. Oturumunuzu ve e-posta doğrulamanızı kontrol edin.',
    'unauthenticated' => 'Rapor göndermek için tekrar giriş yapın.',
    'unavailable' => 'Bağlantı kurulamadı. Lütfen tekrar deneyin.',
    'deadline-exceeded' => 'İstek zaman aşımına uğradı. Lütfen tekrar deneyin.',
    'resource-exhausted' =>
      'Çok fazla işlem yapıldı. Lütfen biraz bekleyip tekrar deneyin.',
    _ => 'Rapor gönderilemedi. Lütfen tekrar deneyin.',
  };

  static String _mapReportsReadError(String code) => switch (code) {
    'permission-denied' =>
      'Rapor geçmişi okuma izni reddedildi. Oturumunuzu ve e-posta doğrulamanızı kontrol edin.',
    'unauthenticated' => 'Raporlarınızı görmek için tekrar giriş yapın.',
    'unavailable' => 'Bağlantı kurulamadı. Lütfen tekrar deneyin.',
    'deadline-exceeded' => 'İstek zaman aşımına uğradı. Lütfen tekrar deneyin.',
    'resource-exhausted' =>
      'Çok fazla işlem yapıldı. Lütfen biraz bekleyip tekrar deneyin.',
    _ => 'Gönderdiğiniz raporlar alınamadı. Lütfen tekrar deneyin.',
  };
}

Future<bool> showReportUserSheet({
  required BuildContext context,
  required String reporterUid,
  required String subjectUid,
  required String subjectDisplayName,
  ReportDataSource? repository,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final submitted = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xF711152D),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) => ReportUserSheet(
      reporterUid: reporterUid,
      subjectUid: subjectUid,
      subjectDisplayName: subjectDisplayName,
      repository: repository,
    ),
  );
  if (submitted == true) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Raporunuz alındı.'),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 3),
        ),
      );
    return true;
  }
  return false;
}

class ReportUserSheet extends StatefulWidget {
  const ReportUserSheet({
    required this.reporterUid,
    required this.subjectUid,
    required this.subjectDisplayName,
    this.repository,
    this.onSubmitted,
    super.key,
  });

  final String reporterUid;
  final String subjectUid;
  final String subjectDisplayName;
  final ReportDataSource? repository;
  final VoidCallback? onSubmitted;

  @override
  State<ReportUserSheet> createState() => _ReportUserSheetState();
}

class _ReportUserSheetState extends State<ReportUserSheet> {
  final TextEditingController _noteController = TextEditingController();
  ReportDataSource? _repository;
  ReportCategory? _selectedReason;
  String? _validationError;
  String? _submitError;
  bool _isSubmitting = false;

  bool get _isSelfReport =>
      widget.reporterUid.isNotEmpty && widget.reporterUid == widget.subjectUid;

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  ReportDataSource _resolveRepository() {
    return _repository ??= widget.repository ?? ReportRepository();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;

    if (_isSelfReport) {
      setState(() {
        _validationError = 'Kendinizi raporlayamazsınız.';
      });
      return;
    }

    final reason = _selectedReason;
    if (reason == null) {
      setState(() {
        _validationError = 'Lütfen bir rapor sebebi seçin.';
        _submitError = null;
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _isSubmitting = true;
      _validationError = null;
      _submitError = null;
    });

    try {
      await _resolveRepository().submitReport(
        reporterUid: widget.reporterUid,
        subjectUid: widget.subjectUid,
        reason: reason,
        note: _noteController.text,
      );
      if (!mounted) return;
      widget.onSubmitted?.call();
      Navigator.of(context).pop(true);
    } on ReportOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _submitError = error.diagnosticMessage;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _submitError =
            'Rapor gönderilemedi. Lütfen tekrar deneyin. (Kod: ${error.runtimeType})';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final cleanName = widget.subjectDisplayName.trim().isEmpty
        ? 'bu kullanıcı'
        : widget.subjectDisplayName.trim();

    return Theme(
      data: PremiumTheme.darkTheme,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(18, 10, 18, 18 + bottomInset),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0x40FFFFFF),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: const Color(0x26FF4F7A),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.flag_outlined,
                        color: Color(0xFFFF718A),
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Kullanıcıyı Rapor Et',
                            style: TextStyle(
                              color: Color(0xFFF4F5FF),
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$cleanName hakkında bildirim gönderin.',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: PremiumTheme.mutedText,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (_isSelfReport)
                  Container(
                    key: const Key('report-self-warning'),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0x24FF4F7A),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0x4DFF4F7A)),
                    ),
                    child: const Text(
                      'Kendinizi raporlayamazsınız.',
                      style: TextStyle(
                        color: Color(0xFFFFB2C2),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                else ...[
                  const Text(
                    'Sebep seçin',
                    style: TextStyle(
                      color: Color(0xFFE6E9F8),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final reason in ReportCategory.values)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _ReasonOptionTile(
                        key: Key('report-reason-${reason.name}'),
                        reason: reason,
                        selected: _selectedReason == reason,
                        enabled: !_isSubmitting,
                        onTap: () {
                          setState(() {
                            _selectedReason = reason;
                            _validationError = null;
                          });
                        },
                      ),
                    ),
                  const SizedBox(height: 8),
                  const Text(
                    'Açıklama (isteğe bağlı)',
                    style: TextStyle(
                      color: Color(0xFFE6E9F8),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('report-note-input'),
                    controller: _noteController,
                    enabled: !_isSubmitting,
                    minLines: 2,
                    maxLines: 4,
                    maxLength: ReportRules.maxNoteLength,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      hintText: 'Kısa bir açıklama ekleyebilirsiniz...',
                    ),
                  ),
                ],
                if (_validationError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _validationError!,
                    key: const Key('report-validation-error'),
                    style: const TextStyle(
                      color: Color(0xFFFF9DB0),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                if (_submitError != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    key: const Key('report-submit-error'),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0x28FF4F7A),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0x52FF4F7A)),
                    ),
                    child: Text(
                      _submitError!,
                      style: const TextStyle(
                        color: Color(0xFFFFB2C2),
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _isSubmitting
                            ? null
                            : () => Navigator.of(context).pop(false),
                        child: const Text('Vazgeç'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: EnanoPressable(
                        enabled: !_isSubmitting && !_isSelfReport,
                        child: ElevatedButton(
                          key: const Key('report-submit-button'),
                          onPressed: (_isSubmitting || _isSelfReport)
                              ? null
                              : () => _submit(),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFFF4F7A),
                            foregroundColor: Colors.white,
                            disabledBackgroundColor: const Color(0x55FF4F7A),
                            minimumSize: const Size.fromHeight(48),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: _isSubmitting
                              ? const SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Text(
                                  'Raporu Gönder',
                                  style: TextStyle(fontWeight: FontWeight.w800),
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReasonOptionTile extends StatelessWidget {
  const _ReasonOptionTile({
    required this.reason,
    required this.selected,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final ReportCategory reason;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final borderColor = selected
        ? const Color(0xFFFF718A)
        : const Color(0x24FFFFFF);
    final background = selected
        ? const Color(0x24FF4F7A)
        : const Color(0x12FFFFFF);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor, width: selected ? 1.4 : 1),
          ),
          child: Row(
            children: [
              Icon(
                reason.icon,
                size: 19,
                color: selected
                    ? const Color(0xFFFF8AA1)
                    : PremiumTheme.mutedText,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      reason.label,
                      style: TextStyle(
                        color: selected
                            ? const Color(0xFFFFF0F3)
                            : const Color(0xFFE6E9F8),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      reason.description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: PremiumTheme.mutedText,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 20,
                color: selected
                    ? const Color(0xFFFF718A)
                    : const Color(0x66B7BED7),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
