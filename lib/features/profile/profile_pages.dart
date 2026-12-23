import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../../core/theme/premium_theme.dart';
import 'profile_image.dart';
import 'profile_model.dart';
import 'profile_repository.dart';

class ProfileViewPage extends StatelessWidget {
  const ProfileViewPage({
    required this.uid,
    required this.email,
    required this.onSignOut,
    this.repository,
    super.key,
  });

  final String uid;
  final String email;
  final Future<void> Function() onSignOut;
  final ProfileDataSource? repository;

  @override
  Widget build(BuildContext context) {
    final profileRepository = repository ?? ProfileRepository();
    return _ProfileScaffold(
      title: 'Profilim',
      child: StreamBuilder<ProfileRecord?>(
        stream: profileRepository.watchProfile(uid),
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
        padding: EdgeInsets.fromLTRB(horizontal, 18, horizontal, 28),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(color: PremiumTheme.panel, width: 5),
                      borderRadius: BorderRadius.circular(32),
                      boxShadow: [
                        BoxShadow(
                          color: PremiumTheme.cyan.withOpacity(.18),
                          blurRadius: 24,
                        ),
                      ],
                    ),
                    child: ProfileAvatar(
                      character: profile.avatarCharacter,
                      background: profile.avatarBackground,
                      pattern: profile.avatarPattern,
                      badge: profile.profileBadge,
                      size: 112,
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                PremiumGlassPanel(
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
              ],
            ),
          ),
        ),
      );
    },
  );
}

class ProfileEditPage extends StatefulWidget {
  const ProfileEditPage({required this.uid, this.repository, super.key});

  final String uid;
  final ProfileDataSource? repository;

  @override
  State<ProfileEditPage> createState() => _ProfileEditPageState();
}

class _ProfileEditPageState extends State<ProfileEditPage> {
  final _formKey = GlobalKey<FormState>();
  final _displayNameController = TextEditingController();
  final _usernameController = TextEditingController();
  final _bioController = TextEditingController();
  late final ProfileDataSource _repository;
  late Future<ProfileRecord?> _initialProfile;
  ProfileRecord? _profile;
  String _avatarCharacter = ProfileAvatarCatalog.defaultCharacter;
  String _avatarBackground = ProfileAvatarCatalog.defaultBackground;
  String _avatarPattern = ProfileAvatarCatalog.defaultPattern;
  String _profileBadge = ProfileAvatarCatalog.defaultBadge;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? ProfileRepository();
    _initialProfile = _loadProfile();
  }

  Future<ProfileRecord?> _loadProfile() async {
    final profile = await _repository.getProfile(widget.uid);
    _profile = profile;
    _displayNameController.text = profile?.displayName ?? '';
    _usernameController.text = profile?.username ?? '';
    _bioController.text = profile?.bio ?? '';
    _avatarCharacter =
        profile?.avatarCharacter ?? ProfileAvatarCatalog.defaultCharacter;
    _avatarBackground =
        profile?.avatarBackground ?? ProfileAvatarCatalog.defaultBackground;
    _avatarPattern =
        profile?.avatarPattern ?? ProfileAvatarCatalog.defaultPattern;
    _profileBadge = profile?.profileBadge ?? ProfileAvatarCatalog.defaultBadge;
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
    final username = ProfileUsernamePolicy.normalize(_usernameController.text);
    if ((_profile?.username?.isNotEmpty ?? false) && username == null) {
      setState(
        () => _error = 'Kullanıcı adı kaldırılamaz; yeni bir adla değiştirin.',
      );
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _repository.saveProfile(
        uid: widget.uid,
        displayName: _displayNameController.text,
        bio: _bioController.text,
        username: username,
        avatarCharacter: _avatarCharacter,
        avatarBackground: _avatarBackground,
        avatarPattern: _avatarPattern,
        profileBadge: _profileBadge,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() => _error = _friendlyError(error));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _friendlyError(Object error) {
    if (error is FirebaseException && error.code == 'permission-denied') {
      final requested = ProfileUsernamePolicy.normalize(
        _usernameController.text,
      );
      if (requested != _profile?.username) {
        return 'Kullanıcı adı alınmış olabilir veya son değişiklikten bu yana 48 saat geçmemiş olabilir. Güvenlik nedeniyle profil değişikliklerinin hiçbiri kaydedilmedi.';
      }
    }
    if (error is StateError || error is ArgumentError) {
      return error
          .toString()
          .replaceFirst('Bad state: ', '')
          .replaceFirst('Invalid argument(s): ', '');
    }
    if (error is FirebaseException) {
      return error.message ??
          'Firebase işlemi tamamlanamadı. Bağlantınızı kontrol edip yeniden deneyin.';
    }
    return 'Profil kaydedilemedi. Bağlantınızı kontrol edip yeniden deneyin.';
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
                        Center(
                          child: Column(
                            children: [
                              ProfileAvatar(
                                key: const Key('avatar-preview'),
                                character: _avatarCharacter,
                                background: _avatarBackground,
                                pattern: _avatarPattern,
                                badge: _profileBadge,
                                size: 104,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Avatar galerisi',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        PremiumGlassPanel(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ProfileAvatarPicker(
                                character: _avatarCharacter,
                                background: _avatarBackground,
                                pattern: _avatarPattern,
                                badge: _profileBadge,
                                onCharacterChanged: (value) =>
                                    setState(() => _avatarCharacter = value),
                                onBackgroundChanged: (value) =>
                                    setState(() => _avatarBackground = value),
                                onPatternChanged: (value) =>
                                    setState(() => _avatarPattern = value),
                                onBadgeChanged: (value) =>
                                    setState(() => _profileBadge = value),
                              ),
                              const SizedBox(height: 20),
                              TextFormField(
                                key: const Key('profile-display-name'),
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
                                key: const Key('profile-username'),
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
                                  final username =
                                      ProfileUsernamePolicy.normalize(value);
                                  if (username == null &&
                                      (_profile?.username?.isNotEmpty ??
                                          false)) {
                                    return 'Mevcut kullanıcı adınızı silmeyin; yeni bir ad girin.';
                                  }
                                  if (username != null &&
                                      !ProfileUsernamePolicy.isValid(
                                        username,
                                      )) {
                                    return '3-24 karakter kullanın; a-z, 0-9, nokta ve alt çizgi geçerlidir. Ayrılmış adlar kullanılamaz.';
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
                                key: const Key('profile-bio'),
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
                                key: const Key('profile-save'),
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
                                    ? 'Doğrulanmış kullanıcılar profilinizi ve avatarınızı görebilir.'
                                    : 'Profilinizi ve avatarınızı yalnızca siz görebilirsiniz.',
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

class ProfileAvatarPicker extends StatelessWidget {
  const ProfileAvatarPicker({
    super.key,
    required this.character,
    required this.background,
    required this.pattern,
    required this.badge,
    required this.onCharacterChanged,
    required this.onBackgroundChanged,
    required this.onPatternChanged,
    required this.onBadgeChanged,
  });

  final String character;
  final String background;
  final String pattern;
  final String badge;
  final ValueChanged<String> onCharacterChanged;
  final ValueChanged<String> onBackgroundChanged;
  final ValueChanged<String> onPatternChanged;
  final ValueChanged<String> onBadgeChanged;

  static const _backgroundColors = <String, Color>{
    'violet': Color(0xFF8B5CF6),
    'cyan': Color(0xFF22D3EE),
    'pink': Color(0xFFEC4899),
    'sunset': Color(0xFFF97316),
    'ocean': Color(0xFF2563EB),
    'graphite': Color(0xFF475569),
  };

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _optionGroup(
        context,
        title: 'Karakter',
        prefix: 'avatar-character',
        options: const {
          'astronaut': 'Astronot',
          'fox': 'Tilki',
          'cat': 'Kedi',
          'robot': 'Robot',
          'owl': 'Baykuş',
          'alien': 'Uzaylı',
        },
        selected: character,
        onChanged: onCharacterChanged,
      ),
      const SizedBox(height: 14),
      _optionGroup(
        context,
        title: 'Arka plan rengi',
        prefix: 'avatar-background',
        options: const {
          'violet': 'Mor',
          'cyan': 'Turkuaz',
          'pink': 'Pembe',
          'sunset': 'Gün batımı',
          'ocean': 'Okyanus',
          'graphite': 'Grafit',
        },
        selected: background,
        onChanged: onBackgroundChanged,
        colorOptions: _backgroundColors,
      ),
      const SizedBox(height: 14),
      _optionGroup(
        context,
        title: 'Desen',
        prefix: 'avatar-pattern',
        options: const {
          'solid': 'Düz',
          'diagonal': 'Çapraz',
          'dots': 'Noktalar',
          'rings': 'Halkalar',
        },
        selected: pattern,
        onChanged: onPatternChanged,
      ),
      const SizedBox(height: 14),
      _optionGroup(
        context,
        title: 'Profil simgesi',
        prefix: 'avatar-badge',
        options: const {
          'none': 'Yok',
          'spark': 'Parıltı',
          'star': 'Yıldız',
          'bolt': 'Şimşek',
          'crown': 'Taç',
          'moon': 'Ay',
        },
        selected: badge,
        onChanged: onBadgeChanged,
      ),
    ],
  );

  Widget _optionGroup(
    BuildContext context, {
    required String title,
    required String prefix,
    required Map<String, String> options,
    required String selected,
    required ValueChanged<String> onChanged,
    Map<String, Color>? colorOptions,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 7),
      Wrap(
        spacing: 7,
        runSpacing: 4,
        children: options.entries.map((option) {
          final color = colorOptions?[option.key];
          return ChoiceChip(
            key: Key('$prefix-${option.key}'),
            selected: selected == option.key,
            onSelected: (value) {
              if (value) onChanged(option.key);
            },
            avatar: color == null
                ? null
                : CircleAvatar(radius: 8, backgroundColor: color),
            label: Text(option.value),
          );
        }).toList(),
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
