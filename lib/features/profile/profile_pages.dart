import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/theme/premium_theme.dart';
import 'profile_image.dart';
import 'profile_model.dart';
import 'profile_repository.dart';

class ProfileViewPage extends StatelessWidget {
  const ProfileViewPage({
    required this.uid,
    required this.email,
    required this.onSignOut,
    super.key,
  });

  final String uid;
  final String email;
  final Future<void> Function() onSignOut;

  @override
  Widget build(BuildContext context) {
    final repository = ProfileRepository();
    return _ProfileScaffold(
      title: 'Profilim',
      child: StreamBuilder<ProfileRecord?>(
        stream: repository.watchProfile(uid),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const _LoadingState(label: 'Profil yükleniyor…');
          }
          if (snapshot.hasError) {
            return _ErrorState(
              message: 'Profil bilgileri alınamadı.',
              onRetry: () => (context as Element).markNeedsBuild(),
            );
          }
          final profile = snapshot.data;
          if (profile == null) {
            return _EmptyProfileState(onEdit: () => _openEdit(context, uid));
          }
          return _ProfileContents(
            profile: profile,
            onEdit: () => _openEdit(context, uid),
            onSettings: () => _openSettings(context, uid, email, onSignOut),
          );
        },
      ),
    );
  }
}

class _ProfileContents extends StatelessWidget {
  const _ProfileContents({
    required this.profile,
    required this.onEdit,
    required this.onSettings,
  });

  final ProfileRecord profile;
  final VoidCallback onEdit;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final horizontal = constraints.maxWidth < 520 ? 16.0 : 28.0;
      return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(horizontal, 4, horizontal, 28),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ProfileImage(path: profile.coverPath, size: 250, cover: true),
                Transform.translate(
                  offset: const Offset(22, -42),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: PremiumTheme.panel, width: 5),
                        borderRadius: BorderRadius.circular(26),
                      ),
                      child: ProfileImage(path: profile.avatarPath, size: 92),
                    ),
                  ),
                ),
                Transform.translate(
                  offset: const Offset(0, -22),
                  child: PremiumGlassPanel(
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          profile.displayName.isEmpty
                              ? 'Görünen ad ekleyin'
                              : profile.displayName,
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          profile.username == null || profile.username!.isEmpty
                              ? 'Kullanıcı adı eklenmedi'
                              : '@${profile.username}',
                          style: const TextStyle(
                            color: PremiumTheme.cyan,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (profile.bio.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          Text(profile.bio),
                        ],
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            FilledButton.icon(
                              onPressed: onEdit,
                              icon: const Icon(Icons.edit_outlined),
                              label: const Text('Profili düzenle'),
                            ),
                            OutlinedButton.icon(
                              onPressed: onSettings,
                              icon: const Icon(Icons.settings_outlined),
                              label: const Text('Hesap ve gizlilik'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class ProfileEditPage extends StatefulWidget {
  const ProfileEditPage({required this.uid, super.key});

  final String uid;

  @override
  State<ProfileEditPage> createState() => _ProfileEditPageState();
}

class _ProfileEditPageState extends State<ProfileEditPage> {
  final _formKey = GlobalKey<FormState>();
  final _displayNameController = TextEditingController();
  final _usernameController = TextEditingController();
  final _bioController = TextEditingController();
  final _picker = ImagePicker();
  late final ProfileRepository _repository;
  late Future<ProfileRecord?> _initialProfile;
  ProfileRecord? _profile;
  bool _saving = false;
  bool _uploadingAvatar = false;
  bool _uploadingCover = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repository = ProfileRepository();
    _initialProfile = _loadProfile();
  }

  Future<ProfileRecord?> _loadProfile() async {
    final profile = await _repository.getProfile(widget.uid);
    _profile = profile;
    _displayNameController.text = profile?.displayName ?? '';
    _usernameController.text = profile?.username ?? '';
    _bioController.text = profile?.bio ?? '';
    return profile;
  }

  @override
  void dispose() {
    _displayNameController.dispose();
    _usernameController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _saving) return;
    final username = _usernameController.text.trim().replaceFirst(
      RegExp(r'^@'),
      '',
    );
    if ((_profile?.username?.isNotEmpty ?? false) && username.isEmpty) {
      setState(
        () => _error = 'Kullanıcı adı kaldırılamaz; yeni bir adla değiştirin.',
      );
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    var profileFieldsSaved = false;
    var usernameChangeRequested = false;
    var usernameChangeSucceeded = false;
    try {
      await _repository.saveProfileFields(
        uid: widget.uid,
        displayName: _displayNameController.text,
        bio: _bioController.text,
      );
      profileFieldsSaved = true;

      final existingUsername = _profile?.username?.toLowerCase();
      usernameChangeRequested =
          username.isNotEmpty && username.toLowerCase() != existingUsername;
      if (usernameChangeRequested) {
        try {
          await _repository.claimUsername(username);
          usernameChangeSucceeded = true;
        } on FirebaseFunctionsException catch (error) {
          throw StateError(_usernameError(error));
        }
      }

      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        final details = _friendlyError(error);
        final message =
            profileFieldsSaved &&
                usernameChangeRequested &&
                !usernameChangeSucceeded
            ? 'Görünen ad ve biyografi kaydedildi; kullanıcı adı değiştirilemedi. $details'
            : profileFieldsSaved
            ? 'Profil alanları kaydedildi ancak işlem tamamlanamadı. $details'
            : details;
        setState(() => _error = message);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _usernameError(FirebaseFunctionsException error) {
    if (error.code == 'not-found' || error.code == 'unavailable') {
      return 'Kullanıcı adı sunucusu henüz etkin değil. Sunucu hazır olduğunda yeniden deneyin.';
    }
    return error.message ?? 'Kullanıcı adı güvenli biçimde güncellenemedi.';
  }

  String _friendlyError(Object error) {
    if (error is StateError || error is ArgumentError)
      return error
          .toString()
          .replaceFirst('Bad state: ', '')
          .replaceFirst('Invalid argument(s): ', '');
    if (error is FirebaseException) {
      return error.message ??
          'Firebase işlemi tamamlanamadı. Bağlantınızı kontrol edip yeniden deneyin.';
    }
    return 'Profil kaydedilemedi. Bağlantınızı kontrol edip yeniden deneyin.';
  }

  Future<void> _pickImage(ProfileImageKind kind) async {
    if (_profile == null) {
      setState(() => _error = 'Önce görünen adınızı kaydedin.');
      return;
    }
    final file = await _picker.pickImage(source: ImageSource.gallery);
    if (file == null || !mounted) return;
    setState(() {
      _error = null;
      if (kind == ProfileImageKind.avatar) {
        _uploadingAvatar = true;
      } else {
        _uploadingCover = true;
      }
    });
    try {
      await _repository.uploadProfileImage(
        uid: widget.uid,
        kind: kind,
        image: file,
      );
      _profile = await _repository.getProfile(widget.uid);
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) setState(() => _error = _friendlyError(error));
    } finally {
      if (mounted) {
        setState(() {
          if (kind == ProfileImageKind.avatar) {
            _uploadingAvatar = false;
          } else {
            _uploadingCover = false;
          }
        });
      }
    }
  }

  Future<void> _removeImage(ProfileImageKind kind) async {
    setState(() {
      _error = null;
      if (kind == ProfileImageKind.avatar) {
        _uploadingAvatar = true;
      } else {
        _uploadingCover = true;
      }
    });
    try {
      await _repository.removeProfileImage(uid: widget.uid, kind: kind);
      _profile = await _repository.getProfile(widget.uid);
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) setState(() => _error = _friendlyError(error));
    } finally {
      if (mounted) {
        setState(() {
          if (kind == ProfileImageKind.avatar) {
            _uploadingAvatar = false;
          } else {
            _uploadingCover = false;
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => _ProfileScaffold(
    title: 'Profili düzenle',
    child: FutureBuilder<ProfileRecord?>(
      future: _initialProfile,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const _LoadingState(label: 'Profil hazırlanıyor…');
        }
        if (snapshot.hasError) {
          return _ErrorState(
            message: 'Profil bilgileri alınamadı.',
            onRetry: () => setState(() => _initialProfile = _loadProfile()),
          );
        }
        final profile = snapshot.data;
        return LayoutBuilder(
          builder: (context, constraints) {
            final horizontal = constraints.maxWidth < 520 ? 16.0 : 28.0;
            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(horizontal, 18, horizontal, 30),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (profile != null) ...[
                          Stack(
                            children: [
                              ProfileImage(
                                path: profile.coverPath,
                                size: 250,
                                cover: true,
                              ),
                              Positioned(
                                right: 12,
                                bottom: 12,
                                child: _MediaAction(
                                  label: 'Kapağı değiştir',
                                  icon: Icons.add_photo_alternate_outlined,
                                  busy: _uploadingCover,
                                  onPressed: _uploadingCover
                                      ? null
                                      : () =>
                                            _pickImage(ProfileImageKind.cover),
                                  onRemove: profile.coverPath == null
                                      ? null
                                      : () => _removeImage(
                                          ProfileImageKind.cover,
                                        ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              ProfileImage(path: profile.avatarPath, size: 76),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _MediaAction(
                                  label: 'Profil fotoğrafını değiştir',
                                  icon: Icons.add_a_photo_outlined,
                                  busy: _uploadingAvatar,
                                  onPressed: _uploadingAvatar
                                      ? null
                                      : () =>
                                            _pickImage(ProfileImageKind.avatar),
                                  onRemove: profile.avatarPath == null
                                      ? null
                                      : () => _removeImage(
                                          ProfileImageKind.avatar,
                                        ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 22),
                        ] else ...[
                          const _InlineNotice(
                            text:
                                'Profil fotoğrafı veya kapak eklemeden önce görünen adınızı kaydedin.',
                          ),
                          const SizedBox(height: 16),
                        ],
                        PremiumGlassPanel(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            children: [
                              TextFormField(
                                controller: _displayNameController,
                                maxLength: 48,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Görünen ad',
                                  prefixIcon: Icon(Icons.badge_outlined),
                                ),
                                validator: (value) {
                                  final length = value?.trim().length ?? 0;
                                  if (length == 0) return 'Görünen ad gerekli.';
                                  if (length > 48)
                                    return 'En fazla 48 karakter kullanın.';
                                  return null;
                                },
                              ),
                              const SizedBox(height: 10),
                              TextFormField(
                                controller: _usernameController,
                                maxLength: 24,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Kullanıcı adı',
                                  prefixText: '@',
                                  prefixIcon: Icon(
                                    Icons.alternate_email_rounded,
                                  ),
                                  helperText:
                                      '3-24 karakter; a-z, 0-9, nokta ve alt çizgi.',
                                ),
                                validator: (value) {
                                  final username = (value ?? '')
                                      .trim()
                                      .replaceFirst(RegExp(r'^@'), '');
                                  if (username.isEmpty &&
                                      (_profile?.username?.isNotEmpty ??
                                          false)) {
                                    return 'Mevcut kullanıcı adınızı silmeyin; yeni bir ad girin.';
                                  }
                                  if (username.isNotEmpty &&
                                      !RegExp(
                                        r'^[A-Za-z0-9][A-Za-z0-9._]{1,22}[A-Za-z0-9]$',
                                      ).hasMatch(username)) {
                                    return '3-24 karakter kullanın; ilk/son karakter harf veya rakam olmalı.';
                                  }
                                  return null;
                                },
                              ),
                              if (profile?.usernameChangedAt != null) ...[
                                const SizedBox(height: 2),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    _cooldownText(profile!.usernameChangedAt!),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 10),
                              TextFormField(
                                controller: _bioController,
                                minLines: 3,
                                maxLines: 5,
                                maxLength: 160,
                                textInputAction: TextInputAction.newline,
                                decoration: const InputDecoration(
                                  labelText: 'Biyografi',
                                  alignLabelWithHint: true,
                                  prefixIcon: Icon(Icons.notes_rounded),
                                ),
                                validator: (value) => (value?.length ?? 0) > 160
                                    ? 'En fazla 160 karakter kullanın.'
                                    : null,
                              ),
                              if (_error != null) ...[
                                const SizedBox(height: 8),
                                _InlineNotice(text: _error!, isError: true),
                              ],
                              const SizedBox(height: 12),
                              PremiumGradientButton(
                                onPressed: _saving ? null : _save,
                                child: _saving
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: PremiumTheme.midnight,
                                        ),
                                      )
                                    : const Text('Değişiklikleri kaydet'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    ),
  );

  String _cooldownText(DateTime changedAt) {
    const cooldown = Duration(hours: 48);
    final availableAt = changedAt.add(cooldown);
    final remaining = availableAt.difference(DateTime.now());
    if (remaining.isNegative || remaining == Duration.zero) {
      return 'Kullanıcı adı değiştirilebilir. Sunucu doğrulaması uygulanır.';
    }
    final hours = remaining.inHours;
    final minutes = remaining.inMinutes.remainder(60);
    return 'Son değişiklikten sonra 48 saat kuralı uygulanır. Yaklaşık $hours sa $minutes dk kaldı.';
  }
}

class ProfileSettingsPage extends StatefulWidget {
  const ProfileSettingsPage({
    required this.uid,
    required this.email,
    required this.onSignOut,
    super.key,
  });

  final String uid;
  final String email;
  final Future<void> Function() onSignOut;

  @override
  State<ProfileSettingsPage> createState() => _ProfileSettingsPageState();
}

class _ProfileSettingsPageState extends State<ProfileSettingsPage> {
  late final ProfileRepository _repository;
  late Future<PrivateProfileSettings> _settings;
  bool? _publicOverride;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repository = ProfileRepository();
    _settings = _loadSettings();
  }

  Future<PrivateProfileSettings> _loadSettings() => _repository
      .getOrCreatePrivateSettings(uid: widget.uid, email: widget.email);

  Future<void> _setVisibility(bool isPublic) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _repository.setProfileVisibility(
        uid: widget.uid,
        email: widget.email,
        isPublic: isPublic,
      );
      if (mounted) setState(() => _publicOverride = isPublic);
    } catch (error) {
      if (mounted) setState(() => _error = _friendlyError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _friendlyError(Object error) {
    if (error is FirebaseException) {
      return error.message ?? 'Ayar kaydedilemedi. Bağlantınızı kontrol edin.';
    }
    return 'Ayar kaydedilemedi. Bağlantınızı kontrol edin.';
  }

  @override
  Widget build(BuildContext context) => _ProfileScaffold(
    title: 'Hesap ve gizlilik',
    child: FutureBuilder<PrivateProfileSettings>(
      future: _settings,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const _LoadingState(label: 'Ayarlar yükleniyor…');
        }
        if (snapshot.hasError) {
          return _ErrorState(
            message: 'Hesap ayarları alınamadı.',
            onRetry: () => setState(() => _settings = _loadSettings()),
          );
        }
        final settings = snapshot.data;
        if (settings == null) {
          return _ErrorState(
            message: 'Hesap ayarları bulunamadı.',
            onRetry: () => setState(() => _settings = _loadSettings()),
          );
        }
        return LayoutBuilder(
          builder: (context, constraints) {
            final horizontal = constraints.maxWidth < 520 ? 16.0 : 28.0;
            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(horizontal, 20, horizontal, 30),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PremiumGlassPanel(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Hesap',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 14),
                            _SettingsRow(
                              label: 'Firebase UID',
                              value: widget.uid,
                            ),
                            _SettingsRow(
                              label: 'E-posta',
                              value: settings.email,
                            ),
                            const _SettingsRow(
                              label: 'Doğrulama',
                              value: 'E-posta doğrulandı',
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              onPressed: _saving
                                  ? null
                                  : () async {
                                      await widget.onSignOut();
                                      if (context.mounted)
                                        Navigator.of(
                                          context,
                                        ).popUntil((route) => route.isFirst);
                                    },
                              icon: const Icon(Icons.logout_rounded),
                              label: const Text('Çıkış yap'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      PremiumGlassPanel(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Gizlilik',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 8),
                            SwitchListTile.adaptive(
                              contentPadding: EdgeInsets.zero,
                              value: _publicOverride ?? settings.isPublic,
                              onChanged: _saving ? null : _setVisibility,
                              title: Text(
                                (_publicOverride ?? settings.isPublic)
                                    ? 'Herkese açık profil'
                                    : 'Gizli profil',
                              ),
                              subtitle: Text(
                                (_publicOverride ?? settings.isPublic)
                                    ? 'Doğrulanmış kullanıcılar profilinizi ve profil görsellerinizi görebilir.'
                                    : 'Profilinizi ve profil görsellerinizi yalnızca siz görebilirsiniz.',
                              ),
                            ),
                            if (_saving) const LinearProgressIndicator(),
                            if (_error != null) ...[
                              const SizedBox(height: 10),
                              _InlineNotice(text: _error!, isError: true),
                            ],
                            const SizedBox(height: 6),
                            Text(
                              'E-posta ve özel hesap bilgileri herkese açık profil belgesinde tutulmaz.',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    ),
  );
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 104,
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        Expanded(
          child: Text(
            value.isEmpty ? 'Oturum açık' : value,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ],
    ),
  );
}

class _MediaAction extends StatelessWidget {
  const _MediaAction({
    required this.label,
    required this.icon,
    required this.busy,
    required this.onPressed,
    this.onRemove,
  });

  final String label;
  final IconData icon;
  final bool busy;
  final VoidCallback? onPressed;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      OutlinedButton.icon(
        onPressed: onPressed,
        icon: busy
            ? const SizedBox(
                width: 15,
                height: 15,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(icon, size: 18),
        label: Text(label),
      ),
      if (onRemove != null)
        TextButton.icon(
          onPressed: busy ? null : onRemove,
          icon: const Icon(Icons.delete_outline_rounded, size: 18),
          label: const Text('Kaldır'),
        ),
    ],
  );
}

class _ProfileScaffold extends StatelessWidget {
  const _ProfileScaffold({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Theme(
    data: PremiumTheme.darkTheme,
    child: Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: Text(title)),
      body: PremiumBackground(child: SafeArea(top: false, child: child)),
    ),
  );
}

class _LoadingState extends StatelessWidget {
  const _LoadingState({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const CircularProgressIndicator(),
        const SizedBox(height: 14),
        Text(label),
      ],
    ),
  );
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: PremiumGlassPanel(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_rounded,
              color: PremiumTheme.pink,
              size: 34,
            ),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Yeniden dene'),
            ),
          ],
        ),
      ),
    ),
  );
}

class _EmptyProfileState extends StatelessWidget {
  const _EmptyProfileState({required this.onEdit});

  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: PremiumGlassPanel(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.person_outline_rounded,
              color: PremiumTheme.cyan,
              size: 42,
            ),
            const SizedBox(height: 12),
            Text(
              'Profiliniz henüz oluşturulmadı',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            const Text(
              'Görünen adınızı ekleyerek profilinizi oluşturun.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Profil oluştur'),
            ),
          ],
        ),
      ),
    ),
  );
}

class _InlineNotice extends StatelessWidget {
  const _InlineNotice({required this.text, this.isError = false});

  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: (isError ? PremiumTheme.pink : PremiumTheme.cyan).withOpacity(.10),
      border: Border.all(
        color: (isError ? PremiumTheme.pink : PremiumTheme.cyan).withOpacity(
          .35,
        ),
      ),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: isError ? const Color(0xFFFFA2D8) : PremiumTheme.mutedText,
      ),
    ),
  );
}

void _openEdit(BuildContext context, String uid) {
  Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => ProfileEditPage(uid: uid)));
}

void _openSettings(
  BuildContext context,
  String uid,
  String email,
  Future<void> Function() onSignOut,
) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          ProfileSettingsPage(uid: uid, email: email, onSignOut: onSignOut),
    ),
  );
}
