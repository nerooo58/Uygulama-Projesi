import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../../core/theme/premium_theme.dart';
import '../friends/friends_model.dart';
import 'profile_image.dart';
import 'report_user_sheet.dart';

class SettingsSectionHeader extends StatelessWidget {
  const SettingsSectionHeader({
    required this.icon,
    required this.title,
    this.subtitle,
    this.accentColor,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final accent = accentColor ?? PremiumTheme.cyan;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: .14),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: accent.withValues(alpha: .32)),
          ),
          child: Icon(icon, size: 19, color: accent),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: PremiumTheme.mutedText,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class SettingsActionTile extends StatelessWidget {
  const SettingsActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.accentColor,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final accent = accentColor ?? PremiumTheme.cyan;
    return EnanoPressable(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Ink(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .045),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withValues(alpha: .12)),
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: .14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 18, color: accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: Color(0xFFF4F5FF),
                          fontWeight: FontWeight.w600,
                          fontSize: 14.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          color: PremiumTheme.mutedText,
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: PremiumTheme.mutedText,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SettingsNoticeBanner extends StatelessWidget {
  const SettingsNoticeBanner({
    required this.text,
    this.isError = false,
    this.isSuccess = false,
    super.key,
  });

  final String text;
  final bool isError;
  final bool isSuccess;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final accent = isError
        ? colorScheme.error
        : (isSuccess ? const Color(0xFF4ADE80) : colorScheme.primary);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: .11),
        border: Border.all(color: accent.withValues(alpha: .36)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: isError ? const Color(0xFFFFB2C2) : colorScheme.onSurface,
          fontSize: 13,
          height: 1.4,
        ),
      ),
    );
  }
}

class SettingsInfoRow extends StatelessWidget {
  const SettingsInfoRow({
    required this.label,
    required this.value,
    this.trailing,
    super.key,
  });

  final String label;
  final String value;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: 96,
          child: Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: PremiumTheme.mutedText),
          ),
        ),
        Expanded(
          child: Text(
            value.isEmpty ? 'Oturum açık' : value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: const Color(0xFFF4F5FF),
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ],
    ),
  );
}

Future<void> showBlockedUsersSheet({
  required BuildContext context,
  required String currentUid,
  required FriendsDataSource friendsRepository,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: const Color(0xF711152D),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: (_) => _BlockedUsersSheet(
    currentUid: currentUid,
    friendsRepository: friendsRepository,
  ),
);

class _BlockedUsersSheet extends StatefulWidget {
  const _BlockedUsersSheet({
    required this.currentUid,
    required this.friendsRepository,
  });

  final String currentUid;
  final FriendsDataSource friendsRepository;

  @override
  State<_BlockedUsersSheet> createState() => _BlockedUsersSheetState();
}

class _BlockedUsersSheetState extends State<_BlockedUsersSheet> {
  List<FriendPerson> _blocked = const <FriendPerson>[];
  bool _loading = true;
  String? _error;
  String? _feedback;
  final Set<String> _unblockingUids = <String>{};

  @override
  void initState() {
    super.initState();
    unawaited(_loadBlocked());
  }

  Future<void> _loadBlocked() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final snapshot = await widget.friendsRepository.loadOverview(
        widget.currentUid,
      );
      if (!mounted) return;
      setState(() {
        _blocked = snapshot.blocked;
        _loading = false;
      });
    } on FriendsOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.diagnosticMessage;
      });
    } on FirebaseException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error =
            'Engellenen kullanıcılar alınamadı. (Kod: ${error.code.isEmpty ? 'unknown' : error.code})';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error =
            'Engellenen kullanıcılar alınamadı. (Kod: ${error.runtimeType})';
      });
    }
  }

  Future<void> _unblock(FriendPerson person) async {
    if (_unblockingUids.contains(person.uid)) return;
    setState(() {
      _unblockingUids.add(person.uid);
      _error = null;
      _feedback = null;
    });
    try {
      await widget.friendsRepository.unblockUser(
        currentUid: widget.currentUid,
        targetUid: person.uid,
      );
      if (!mounted) return;
      final label = person.profile.displayName.trim().isEmpty
          ? 'Kullanıcı'
          : person.profile.displayName.trim();
      setState(() {
        _blocked = _blocked
            .where((entry) => entry.uid != person.uid)
            .toList(growable: false);
        _unblockingUids.remove(person.uid);
        _feedback = '$label kullanıcısının engeli kaldırıldı.';
      });
    } on FriendsOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _unblockingUids.remove(person.uid);
        _error = error.diagnosticMessage;
      });
    } on FirebaseException catch (error) {
      if (!mounted) return;
      setState(() {
        _unblockingUids.remove(person.uid);
        _error =
            'Engel kaldırılamadı. (Kod: ${error.code.isEmpty ? 'unknown' : error.code})';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _unblockingUids.remove(person.uid);
        _error = 'Engel kaldırılamadı. (Kod: ${error.runtimeType})';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.72;
    return Theme(
      data: PremiumTheme.darkTheme,
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 20),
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
                const SettingsSectionHeader(
                  icon: Icons.block_rounded,
                  title: 'Engellenen Kullanıcılar',
                  subtitle: 'Engelini kaldırmak istediğiniz kişiyi seçin.',
                  accentColor: Color(0xFFFF718A),
                ),
                if (_feedback != null) ...[
                  const SizedBox(height: 12),
                  SettingsNoticeBanner(
                    key: const Key('blocked-users-feedback'),
                    text: _feedback!,
                    isSuccess: true,
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  SettingsNoticeBanner(
                    key: const Key('blocked-users-error'),
                    text: _error!,
                    isError: true,
                  ),
                ],
                const SizedBox(height: 14),
                Flexible(
                  child: _loading
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 28),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      : _blocked.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _error != null
                                    ? Icons.cloud_off_rounded
                                    : Icons.verified_user_outlined,
                                size: 34,
                                color: PremiumTheme.mutedText,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                _error != null
                                    ? 'Liste yüklenemedi.'
                                    : 'Engellenmiş kullanıcı bulunmuyor.',
                                key: const Key('blocked-users-empty'),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: PremiumTheme.mutedText,
                                ),
                              ),
                              if (_error != null) ...[
                                const SizedBox(height: 10),
                                TextButton.icon(
                                  onPressed: () => unawaited(_loadBlocked()),
                                  icon: const Icon(Icons.refresh_rounded),
                                  label: const Text('Yeniden dene'),
                                ),
                              ],
                            ],
                          ),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          itemCount: _blocked.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final person = _blocked[index];
                            final profile = person.profile;
                            final name = profile.displayName.trim().isEmpty
                                ? 'Kullanıcı'
                                : profile.displayName.trim();
                            final busy = _unblockingUids.contains(person.uid);
                            return Container(
                              key: Key('blocked-user-row-${person.uid}'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: .045),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: .12),
                                ),
                              ),
                              child: Row(
                                children: [
                                  ProfileAvatar(
                                    character: profile.avatarCharacter,
                                    background: profile.avatarBackground,
                                    pattern: profile.avatarPattern,
                                    badge: profile.profileBadge,
                                    photoUrl: profile.photoUrl,
                                    size: 40,
                                    circular: true,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Color(0xFFF4F5FF),
                                            fontWeight: FontWeight.w600,
                                            fontSize: 14,
                                          ),
                                        ),
                                        if (profile.username != null &&
                                            profile.username!.isNotEmpty)
                                          Text(
                                            '@${profile.username}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: PremiumTheme.mutedText,
                                              fontSize: 12,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  OutlinedButton(
                                    key: Key('unblock-user-${person.uid}'),
                                    onPressed: busy
                                        ? null
                                        : () => unawaited(_unblock(person)),
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(0, 38),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                    ),
                                    child: busy
                                        ? const SizedBox.square(
                                            dimension: 15,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Text('Engeli Kaldır'),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showSubmittedReportsSheet({
  required BuildContext context,
  required String currentUid,
  required SubmittedReportsDataSource reportsRepository,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: const Color(0xF711152D),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: (_) => _SubmittedReportsSheet(
    currentUid: currentUid,
    reportsRepository: reportsRepository,
  ),
);

class _SubmittedReportsSheet extends StatefulWidget {
  const _SubmittedReportsSheet({
    required this.currentUid,
    required this.reportsRepository,
  });

  final String currentUid;
  final SubmittedReportsDataSource reportsRepository;

  @override
  State<_SubmittedReportsSheet> createState() => _SubmittedReportsSheetState();
}

class _SubmittedReportsSheetState extends State<_SubmittedReportsSheet> {
  List<SubmittedReportRecord> _reports = const <SubmittedReportRecord>[];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_loadReports());
  }

  Future<void> _loadReports() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final loaded = await widget.reportsRepository.loadSubmittedReports(
        widget.currentUid,
      );
      if (!mounted) return;
      setState(() {
        _reports = loaded;
        _loading = false;
      });
    } on ReportOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.diagnosticMessage;
      });
    } on FirebaseException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error =
            'Rapor geçmişi alınamadı. (Kod: ${error.code.isEmpty ? 'unknown' : error.code})';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Rapor geçmişi alınamadı. (Kod: ${error.runtimeType})';
      });
    }
  }

  String _formatDate(DateTime? createdAt) {
    if (createdAt == null) return 'Tarih bekleniyor';
    final local = createdAt.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$day.$month.${local.year} $hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.72;
    return Theme(
      data: PremiumTheme.darkTheme,
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 20),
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
                const SettingsSectionHeader(
                  icon: Icons.flag_outlined,
                  title: 'Gönderdiğim Raporlar',
                  subtitle: 'Güvenlik ekibine ilettiğiniz son bildirimler.',
                  accentColor: PremiumTheme.pink,
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  SettingsNoticeBanner(
                    key: const Key('submitted-reports-error'),
                    text: _error!,
                    isError: true,
                  ),
                ],
                const SizedBox(height: 14),
                Flexible(
                  child: _loading
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 28),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      : _reports.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _error != null
                                    ? Icons.cloud_off_rounded
                                    : Icons.shield_outlined,
                                size: 34,
                                color: PremiumTheme.mutedText,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                _error != null
                                    ? 'Raporlar yüklenemedi.'
                                    : 'Henüz gönderilmiş bir raporunuz yok.',
                                key: const Key('submitted-reports-empty'),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: PremiumTheme.mutedText,
                                ),
                              ),
                              if (_error != null) ...[
                                const SizedBox(height: 10),
                                TextButton.icon(
                                  onPressed: () => unawaited(_loadReports()),
                                  icon: const Icon(Icons.refresh_rounded),
                                  label: const Text('Yeniden dene'),
                                ),
                              ],
                            ],
                          ),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          itemCount: _reports.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final report = _reports[index];
                            return Container(
                              key: Key('submitted-report-card-${report.id}'),
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: .045),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: .12),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: PremiumTheme.pink.withValues(
                                            alpha: .16,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: Text(
                                          report.categoryLabel,
                                          style: const TextStyle(
                                            color: Color(0xFFFFB2DC),
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      const Spacer(),
                                      Text(
                                        _formatDate(report.createdAt),
                                        style: const TextStyle(
                                          color: PremiumTheme.mutedText,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    report.details.trim().isEmpty
                                        ? report.categoryLabel
                                        : report.details.trim(),
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xFFE6E9F8),
                                      fontSize: 13,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
