import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/auth/auth_error_message.dart';
import '../../core/media/cloudinary_config.dart';
import '../../core/media/media_upload_service.dart';
import '../../core/theme/premium_theme.dart';
import '../../core/update/update_manifest.dart';
import '../../core/update/update_service.dart';
import '../friends/friends_model.dart';
import '../friends/friends_repository.dart';
import '../update/update_gate_page.dart';
import 'app_settings_store.dart';
import 'profile_image.dart';
import 'profile_image_crop_page.dart';
import 'profile_model.dart';
import 'profile_repository.dart';
import 'report_user_sheet.dart';
import 'settings_security_sections.dart';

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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = constraints.maxWidth < 520 ? 16.0 : 28.0;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(horizontal, 18, horizontal, 28),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: PremiumGlassPanel(
                padding: EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ProfileBanner(
                      background: profile.avatarBackground,
                      pattern: profile.avatarPattern,
                      bannerUrl: profile.bannerUrl,
                      height: 112,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(25),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Transform.translate(
                            offset: const Offset(0, -38),
                            child: Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: colorScheme.surface,
                                  width: 4,
                                ),
                              ),
                              child: ProfileAvatar(
                                character: profile.avatarCharacter,
                                background: profile.avatarBackground,
                                pattern: profile.avatarPattern,
                                badge: profile.profileBadge,
                                photoUrl: profile.photoUrl,
                                size: 84,
                                circular: true,
                              ),
                            ),
                          ),
                          Text(
                            profile.displayName.isEmpty
                                ? 'Görünen ad ekleyin'
                                : profile.displayName,
                            style: theme.textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            profile.username == null ||
                                    profile.username!.isEmpty
                                ? 'Kullanıcı adı eklenmedi'
                                : '@${profile.username}',
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (profile.bio.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Text(profile.bio, style: theme.textTheme.bodyLarge),
                          ],
                          const SizedBox(height: 18),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              FilledButton.icon(
                                onPressed: onEdit,
                                icon: const Icon(Icons.edit_outlined),
                                label: const Text('Profili Düzenle'),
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
          ),
        );
      },
    );
  }
}

class ProfileEditPage extends StatefulWidget {
  const ProfileEditPage({
    required this.uid,
    this.repository,
    this.mediaService,
    super.key,
  });

  final String uid;
  final ProfileDataSource? repository;
  final MediaUploadDataSource? mediaService;

  @override
  State<ProfileEditPage> createState() => _ProfileEditPageState();
}

class _ProfileEditPageState extends State<ProfileEditPage> {
  final _formKey = GlobalKey<FormState>();
  final _displayNameController = TextEditingController();
  final _usernameController = TextEditingController();
  final _bioController = TextEditingController();
  late final ProfileDataSource _repository;
  late final MediaUploadDataSource _mediaService;
  late final Listenable _formListenable = Listenable.merge([
    _displayNameController,
    _usernameController,
    _bioController,
  ]);
  late Future<ProfileRecord?> _initialProfile;
  Timer? _cooldownTimer;
  ProfileRecord? _profile;
  String _avatarCharacter = ProfileAvatarCatalog.defaultCharacter;
  String _avatarBackground = ProfileAvatarCatalog.defaultBackground;
  String _avatarPattern = ProfileAvatarCatalog.defaultPattern;
  String _profileBadge = ProfileAvatarCatalog.defaultBadge;
  String? _photoUrl;
  String? _bannerUrl;
  bool _uploadingPhoto = false;
  bool _uploadingBanner = false;
  final ValueNotifier<Duration> _remainingCooldown = ValueNotifier<Duration>(
    Duration.zero,
  );
  bool _saving = false;
  String? _error;
  String? _successMessage;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? ProfileRepository();
    _mediaService = widget.mediaService ?? MediaUploadService();
    _initialProfile = _loadProfile();
  }

  Future<ProfileRecord?> _loadProfile() async {
    final profile = await _repository.getProfile(widget.uid);
    if (!mounted) return profile;
    _applyProfile(profile);
    return profile;
  }

  void _applyProfile(ProfileRecord? profile) {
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
    _photoUrl = profile?.photoUrl;
    _bannerUrl = profile?.bannerUrl;
    _syncCooldownTimer();
  }

  void _syncCooldownTimer() {
    _cooldownTimer?.cancel();
    _cooldownTimer = null;
    final hasUsername = _profile?.username?.isNotEmpty ?? false;
    final remaining = hasUsername
        ? ProfileUsernamePolicy.remainingCooldown(_profile?.usernameChangedAt)
        : Duration.zero;
    _remainingCooldown.value = remaining;

    if (remaining > Duration.zero) {
      _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        final next = ProfileUsernamePolicy.remainingCooldown(
          _profile?.usernameChangedAt,
        );
        if (next <= Duration.zero) {
          timer.cancel();
          _cooldownTimer = null;
          _remainingCooldown.value = Duration.zero;
          setState(() {});
          return;
        }
        final previousLabel = ProfileUsernamePolicy.formatCooldown(
          _remainingCooldown.value,
        );
        final nextLabel = ProfileUsernamePolicy.formatCooldown(next);
        if (nextLabel != previousLabel) {
          _remainingCooldown.value = next;
        }
      });
    }
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _remainingCooldown.dispose();
    _displayNameController.dispose();
    _usernameController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  bool get _isUsernameLocked =>
      (_profile?.username?.isNotEmpty ?? false) &&
      _remainingCooldown.value > Duration.zero;

  void _clearSuccessOnInput() {
    if (_successMessage != null) {
      setState(() => _successMessage = null);
    }
  }

  bool get _hasChanges {
    final profile = _profile;
    if (profile == null) return true;
    final normalizedDraftUsername =
        ProfileUsernamePolicy.normalize(_usernameController.text) ?? '';
    final currentUsername = profile.username ?? '';
    final detailsChanged =
        _displayNameController.text.trim() != profile.displayName.trim() ||
        _bioController.text.trim() != profile.bio.trim() ||
        _avatarCharacter != profile.avatarCharacter ||
        _avatarBackground != profile.avatarBackground ||
        _avatarPattern != profile.avatarPattern ||
        _profileBadge != profile.profileBadge ||
        (_photoUrl ?? '') != (profile.photoUrl ?? '') ||
        (_bannerUrl ?? '') != (profile.bannerUrl ?? '');
    final usernameChanged =
        !_isUsernameLocked && normalizedDraftUsername != currentUsername;
    return detailsChanged || usernameChanged;
  }

  Future<void> _uploadProfileImage({required bool isBanner}) async {
    if (_saving || _uploadingPhoto || _uploadingBanner) return;
    if (!_mediaService.isConfigured) {
      setState(() {
        _error = CloudinaryConfig.notConfiguredMessage;
        _successMessage = null;
      });
      return;
    }

    setState(() {
      if (isBanner) {
        _uploadingBanner = true;
      } else {
        _uploadingPhoto = true;
      }
      _error = null;
      _successMessage = null;
    });

    try {
      final picked = await _mediaService.pickPhoto(PhotoPickSource.gallery);
      if (!mounted || picked == null) return;
      final cropped = await Navigator.of(context).push<PickedPhotoData>(
        MaterialPageRoute<PickedPhotoData>(
          builder: (_) =>
              ProfileImageCropPage(photo: picked, isBanner: isBanner),
        ),
      );
      if (!mounted || cropped == null) return;
      MediaUploadService.validatePhoto(cropped);
      final url = await _mediaService.uploadPhoto(
        photo: cropped,
        folder: CloudinaryConfig.profileFolder,
      );
      if (!mounted) return;
      setState(() {
        if (isBanner) {
          _bannerUrl = url;
        } else {
          _photoUrl = url;
        }
      });
    } on MediaUploadException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Fotoğraf yüklenemedi. Lütfen tekrar deneyin.');
    } finally {
      if (mounted) {
        setState(() {
          if (isBanner) {
            _uploadingBanner = false;
          } else {
            _uploadingPhoto = false;
          }
        });
      }
    }
  }

  Future<void> _save() async {
    if (_saving || _uploadingPhoto || _uploadingBanner || !_hasChanges) return;
    if (!_formKey.currentState!.validate()) return;

    final effectiveUsername = _isUsernameLocked
        ? _profile?.username
        : ProfileUsernamePolicy.normalize(_usernameController.text);

    if (!_isUsernameLocked &&
        (_profile?.username?.isNotEmpty ?? false) &&
        effectiveUsername == null) {
      setState(() {
        _error = 'Kullanıcı adı kaldırılamaz; yeni bir adla değiştirin.';
        _successMessage = null;
      });
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
      _successMessage = null;
    });

    final hadPhotoUrl = _profile?.photoUrl?.isNotEmpty ?? false;
    final hadBannerUrl = _profile?.bannerUrl?.isNotEmpty ?? false;
    final clearPhotoUrl = _photoUrl == null && hadPhotoUrl;
    final clearBannerUrl = _bannerUrl == null && hadBannerUrl;

    try {
      final result = await _repository.saveProfile(
        uid: widget.uid,
        displayName: _displayNameController.text,
        bio: _bioController.text,
        username: effectiveUsername,
        avatarCharacter: _avatarCharacter,
        avatarBackground: _avatarBackground,
        avatarPattern: _avatarPattern,
        profileBadge: _profileBadge,
        photoUrl: _photoUrl,
        bannerUrl: _bannerUrl,
        clearPhotoUrl: clearPhotoUrl,
        clearBannerUrl: clearBannerUrl,
      );
      if (!mounted) return;
      setState(() {
        _applyProfile(result.savedProfile);
        if (result.usernameError != null) {
          _error = result.usernameError;
          _successMessage =
              'Görünen ad, biyografi ve görünüm değişiklikleri kaydedildi.';
        } else {
          _successMessage = 'Değişiklikler başarıyla kaydedildi.';
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _friendlyError(error);
        _successMessage = null;
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _friendlyError(Object error) {
    if (error is FirebaseException) {
      if (error.code == 'permission-denied') {
        return 'Profil değişiklikleri kaydedilemedi. Oturumunuzu ve izinlerinizi kontrol edip yeniden deneyin.';
      }
      if (error.code == 'unavailable' || error.code == 'deadline-exceeded') {
        return 'Ağa bağlanılamadı. İnternet bağlantınızı kontrol edip yeniden deneyin.';
      }
      return error.message ??
          'Firebase işlemi tamamlanamadı. Bağlantınızı kontrol edip yeniden deneyin.';
    }
    if (error is StateError || error is ArgumentError) {
      return error
          .toString()
          .replaceFirst('Bad state: ', '')
          .replaceFirst('Invalid argument(s): ', '');
    }
    return 'Profil kaydedilemedi. Bağlantınızı kontrol edip yeniden deneyin.';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return _ProfileScaffold(
      title: 'Profili Düzenle',
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 16),
          child: Center(
            child: RepaintBoundary(
              child: ShaderMask(
                blendMode: BlendMode.srcIn,
                shaderCallback: PremiumTheme.accentGradient.createShader,
                child: const Text(
                  'ENANO',
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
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

          return LayoutBuilder(
            builder: (context, constraints) {
              final horizontal = constraints.maxWidth < 520 ? 16.0 : 28.0;
              final isNarrow = constraints.maxWidth < 460;

              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(horizontal, 12, horizontal, 32),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'KART ÖNİZLEMESİ',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.textTheme.bodyMedium?.color,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.4,
                            ),
                          ),
                          const SizedBox(height: 10),
                          ListenableBuilder(
                            listenable: _formListenable,
                            builder: (context, _) {
                              final previewName =
                                  _displayNameController.text.trim().isEmpty
                                  ? 'Görünen Ad'
                                  : _displayNameController.text.trim();
                              final previewUsername = _isUsernameLocked
                                  ? (_profile?.username ?? '')
                                  : (ProfileUsernamePolicy.normalize(
                                          _usernameController.text,
                                        ) ??
                                        '');
                              final previewBio = _bioController.text.trim();
                              return _LiveProfileCardPreview(
                                displayName: previewName,
                                username: previewUsername,
                                bio: previewBio,
                                character: _avatarCharacter,
                                background: _avatarBackground,
                                pattern: _avatarPattern,
                                badge: _profileBadge,
                                photoUrl: _photoUrl,
                                bannerUrl: _bannerUrl,
                              );
                            },
                          ),
                          const SizedBox(height: 18),
                          PremiumGlassPanel(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  'Hazır Avatar Seçimi',
                                  style: theme.textTheme.titleMedium,
                                ),
                                const SizedBox(height: 12),
                                _PresetAvatarGrid(
                                  selectedCharacter: _photoUrl == null
                                      ? _avatarCharacter
                                      : '',
                                  background: _avatarBackground,
                                  pattern: _avatarPattern,
                                  compact: isNarrow,
                                  onSelected: (value) => setState(() {
                                    _avatarCharacter = value;
                                    _photoUrl = null;
                                    _error = null;
                                    _successMessage = null;
                                  }),
                                ),
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  children: [
                                    OutlinedButton.icon(
                                      key: const Key(
                                        'profile-upload-photo-button',
                                      ),
                                      onPressed:
                                          (_saving ||
                                              _uploadingPhoto ||
                                              _uploadingBanner)
                                          ? null
                                          : () => _uploadProfileImage(
                                              isBanner: false,
                                            ),
                                      icon: _uploadingPhoto
                                          ? const SizedBox.square(
                                              dimension: 16,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            )
                                          : const Icon(
                                              Icons.photo_library_outlined,
                                              size: 18,
                                            ),
                                      label: Text(
                                        _uploadingPhoto
                                            ? 'Yükleniyor…'
                                            : 'Fotoğraf Yükle',
                                      ),
                                    ),
                                    if (_photoUrl != null)
                                      TextButton.icon(
                                        key: const Key(
                                          'profile-clear-photo-button',
                                        ),
                                        onPressed:
                                            (_saving ||
                                                _uploadingPhoto ||
                                                _uploadingBanner)
                                            ? null
                                            : () => setState(() {
                                                _photoUrl = null;
                                                _error = null;
                                                _successMessage = null;
                                              }),
                                        icon: const Icon(
                                          Icons.close_rounded,
                                          size: 18,
                                        ),
                                        label: const Text('Fotoğrafı Kaldır'),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 20),
                                Divider(height: 1, color: theme.dividerColor),
                                const SizedBox(height: 20),
                                Text(
                                  'Hazır Banner Seçimi',
                                  style: theme.textTheme.titleMedium,
                                ),
                                const SizedBox(height: 12),
                                _PresetBannerGrid(
                                  selectedBackground: _bannerUrl == null
                                      ? _avatarBackground
                                      : '',
                                  selectedPattern: _bannerUrl == null
                                      ? _avatarPattern
                                      : '',
                                  compact: isNarrow,
                                  onSelected: (banner) => setState(() {
                                    _avatarBackground = banner.background;
                                    _avatarPattern = banner.pattern;
                                    _bannerUrl = null;
                                    _error = null;
                                    _successMessage = null;
                                  }),
                                ),
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  children: [
                                    OutlinedButton.icon(
                                      key: const Key(
                                        'profile-upload-banner-button',
                                      ),
                                      onPressed:
                                          (_saving ||
                                              _uploadingPhoto ||
                                              _uploadingBanner)
                                          ? null
                                          : () => _uploadProfileImage(
                                              isBanner: true,
                                            ),
                                      icon: _uploadingBanner
                                          ? const SizedBox.square(
                                              dimension: 16,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            )
                                          : const Icon(
                                              Icons.wallpaper_outlined,
                                              size: 18,
                                            ),
                                      label: Text(
                                        _uploadingBanner
                                            ? 'Yükleniyor…'
                                            : 'Banner Yükle',
                                      ),
                                    ),
                                    if (_bannerUrl != null)
                                      TextButton.icon(
                                        key: const Key(
                                          'profile-clear-banner-button',
                                        ),
                                        onPressed:
                                            (_saving ||
                                                _uploadingPhoto ||
                                                _uploadingBanner)
                                            ? null
                                            : () => setState(() {
                                                _bannerUrl = null;
                                                _error = null;
                                                _successMessage = null;
                                              }),
                                        icon: const Icon(
                                          Icons.close_rounded,
                                          size: 18,
                                        ),
                                        label: const Text('Bannerı Kaldır'),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 22),
                                Divider(height: 1, color: theme.dividerColor),
                                const SizedBox(height: 20),
                                TextFormField(
                                  key: const Key('profile-display-name'),
                                  controller: _displayNameController,
                                  maxLength: 48,
                                  textInputAction: TextInputAction.next,
                                  decoration: const InputDecoration(
                                    labelText: 'Görünen Ad',
                                    prefixIcon: Icon(Icons.badge_outlined),
                                  ),
                                  onChanged: (_) => _clearSuccessOnInput(),
                                  validator: (value) {
                                    final length = value?.trim().length ?? 0;
                                    if (length == 0) {
                                      return 'Görünen ad gerekli.';
                                    }
                                    if (length > 48) {
                                      return 'En fazla 48 karakter kullanın.';
                                    }
                                    return null;
                                  },
                                ),
                                const SizedBox(height: 12),
                                ValueListenableBuilder<Duration>(
                                  valueListenable: _remainingCooldown,
                                  builder: (context, remaining, _) {
                                    final locked =
                                        (_profile?.username?.isNotEmpty ??
                                            false) &&
                                        remaining > Duration.zero;
                                    return TextFormField(
                                      key: const Key('profile-username'),
                                      controller: _usernameController,
                                      maxLength: 24,
                                      readOnly: locked,
                                      enableInteractiveSelection: true,
                                      inputFormatters: const [
                                        _StripLeadingAtFormatter(),
                                      ],
                                      textInputAction: TextInputAction.next,
                                      decoration: InputDecoration(
                                        labelText: 'Kullanıcı Adı',
                                        prefixIcon: const Icon(
                                          Icons.alternate_email_rounded,
                                        ),
                                        suffixIcon: locked
                                            ? Icon(
                                                Icons.lock_outline_rounded,
                                                color: colorScheme.primary,
                                              )
                                            : null,
                                        helperText: locked
                                            ? ProfileUsernamePolicy.formatCooldown(
                                                remaining,
                                              )
                                            : '3-24 karakter; a-z, 0-9, nokta ve alt çizgi.',
                                        helperStyle: locked
                                            ? theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                    color: colorScheme.primary,
                                                    fontWeight: FontWeight.w600,
                                                  )
                                            : null,
                                        filled: true,
                                        fillColor: locked
                                            ? colorScheme.onSurface.withValues(
                                                alpha: .03,
                                              )
                                            : null,
                                      ),
                                      onChanged: (_) {
                                        if (locked) return;
                                        _clearSuccessOnInput();
                                      },
                                      validator: (value) {
                                        if (locked) return null;
                                        final normalized =
                                            ProfileUsernamePolicy.normalize(
                                              value,
                                            );
                                        if (normalized == null &&
                                            (_profile?.username?.isNotEmpty ??
                                                false)) {
                                          return 'Mevcut kullanıcı adınızı silmeyin; yeni bir ad girin.';
                                        }
                                        if (normalized != null &&
                                            !ProfileUsernamePolicy.isValid(
                                              normalized,
                                            )) {
                                          return '3-24 karakter kullanın; a-z, 0-9, nokta ve alt çizgi geçerlidir. Ayrılmış adlar kullanılamaz.';
                                        }
                                        return null;
                                      },
                                    );
                                  },
                                ),
                                const SizedBox(height: 12),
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
                                  onChanged: (_) => _clearSuccessOnInput(),
                                  validator: (value) =>
                                      (value?.trim().length ?? 0) > 160
                                      ? 'En fazla 160 karakter kullanın.'
                                      : null,
                                ),
                                if (_error != null) ...[
                                  const SizedBox(height: 10),
                                  _InlineNotice(text: _error!, isError: true),
                                ],
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 200),
                                  switchInCurve: Curves.easeOutCubic,
                                  switchOutCurve: Curves.easeInCubic,
                                  transitionBuilder: (child, animation) =>
                                      ScaleTransition(
                                        scale: Tween<double>(
                                          begin: 0.94,
                                          end: 1.0,
                                        ).animate(animation),
                                        child: child,
                                      ),
                                  child: _successMessage != null
                                      ? Padding(
                                          key: ValueKey<String>(
                                            _successMessage!,
                                          ),
                                          padding: const EdgeInsets.only(
                                            top: 10,
                                          ),
                                          child: _InlineNotice(
                                            text: _successMessage!,
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                                const SizedBox(height: 16),
                                ListenableBuilder(
                                  listenable: _formListenable,
                                  builder: (context, _) =>
                                      PremiumGradientButton(
                                        key: const Key('profile-save'),
                                        onPressed: (_saving || !_hasChanges)
                                            ? null
                                            : _save,
                                        child: _saving
                                            ? SizedBox(
                                                width: 20,
                                                height: 20,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color:
                                                          colorScheme.onPrimary,
                                                    ),
                                              )
                                            : const Text(
                                                'Değişiklikleri Kaydet',
                                              ),
                                      ),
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
  }
}

class _LiveProfileCardPreview extends StatelessWidget {
  const _LiveProfileCardPreview({
    required this.displayName,
    required this.username,
    required this.bio,
    required this.character,
    required this.background,
    required this.pattern,
    required this.badge,
    this.photoUrl,
    this.bannerUrl,
  });

  final String displayName;
  final String username;
  final String bio;
  final String character;
  final String background;
  final String pattern;
  final String badge;
  final String? photoUrl;
  final String? bannerUrl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return PremiumGlassPanel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(25)),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: KeyedSubtree(
                key: ValueKey<String>(
                  'banner-$background-$pattern-${bannerUrl ?? ''}',
                ),
                child: ProfileBanner(
                  key: const Key('banner-preview'),
                  background: background,
                  pattern: pattern,
                  bannerUrl: bannerUrl,
                  height: 104,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Transform.translate(
                      offset: const Offset(0, -28),
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: colorScheme.surface,
                            width: 4,
                          ),
                        ),
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          switchInCurve: Curves.easeOutBack,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder: (child, animation) =>
                              ScaleTransition(scale: animation, child: child),
                          child: KeyedSubtree(
                            key: ValueKey<String>(
                              'avatar-$character-$background-$pattern-$badge-${photoUrl ?? ''}',
                            ),
                            child: ProfileAvatar(
                              key: const Key('avatar-preview'),
                              character: character,
                              background: background,
                              pattern: pattern,
                              badge: badge,
                              photoUrl: photoUrl,
                              size: 72,
                              circular: true,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 10, bottom: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleLarge,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              username.isEmpty
                                  ? 'Kullanıcı adı eklenmedi'
                                  : '@$username',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colorScheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                if (bio.isNotEmpty) ...[
                  Text(bio, style: theme.textTheme.bodyLarge),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PresetAvatarGrid extends StatelessWidget {
  const _PresetAvatarGrid({
    required this.selectedCharacter,
    required this.background,
    required this.pattern,
    required this.compact,
    required this.onSelected,
  });

  final String selectedCharacter;
  final String background;
  final String pattern;
  final bool compact;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    const items = ProfileAvatarCatalog.presetAvatars;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    Widget buildTile(ProfilePresetAvatar preset) {
      final selected = selectedCharacter == preset.key;
      return EnanoPressable(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: Key('avatar-character-${preset.key}'),
            borderRadius: BorderRadius.circular(16),
            onTap: () => onSelected(preset.key),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            decoration: BoxDecoration(
              color: selected
                  ? colorScheme.primary.withValues(alpha: .14)
                  : colorScheme.onSurface.withValues(alpha: .035),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? colorScheme.primary : theme.dividerColor,
                width: selected ? 1.6 : 1,
              ),
            ),
            child: Stack(
              children: [
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ProfileAvatar(
                        character: preset.key,
                        background: background,
                        pattern: pattern,
                        badge: 'none',
                        size: 52,
                        circular: true,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        preset.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontSize: 12,
                          color: selected
                              ? colorScheme.onSurface
                              : theme.textTheme.bodyMedium?.color,
                        ),
                      ),
                    ],
                  ),
                ),
                if (selected)
                  Positioned(
                    top: 0,
                    right: 0,
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: colorScheme.primary,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.check_rounded,
                        size: 13,
                        color: colorScheme.onPrimary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        ),
      );
    }

    if (compact) {
      return Column(
        children: [
          Row(
            children: [
              Expanded(child: buildTile(items[0])),
              const SizedBox(width: 10),
              Expanded(child: buildTile(items[1])),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: buildTile(items[2])),
              const SizedBox(width: 10),
              Expanded(child: buildTile(items[3])),
            ],
          ),
        ],
      );
    }

    return Row(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(child: buildTile(items[i])),
        ],
      ],
    );
  }
}

class _PresetBannerGrid extends StatelessWidget {
  const _PresetBannerGrid({
    required this.selectedBackground,
    required this.selectedPattern,
    required this.compact,
    required this.onSelected,
  });

  final String selectedBackground;
  final String selectedPattern;
  final bool compact;
  final ValueChanged<ProfilePresetBanner> onSelected;

  @override
  Widget build(BuildContext context) {
    const items = ProfileAvatarCatalog.presetBanners;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    Widget buildTile(ProfilePresetBanner banner) {
      final selected =
          selectedBackground == banner.background &&
          selectedPattern == banner.pattern;
      return EnanoPressable(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: Key('banner-preset-${banner.id}'),
            borderRadius: BorderRadius.circular(16),
            onTap: () => onSelected(banner),
          child: Container(
            decoration: BoxDecoration(
              color: selected
                  ? colorScheme.primary.withValues(alpha: .14)
                  : colorScheme.onSurface.withValues(alpha: .035),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? colorScheme.primary : theme.dividerColor,
                width: selected ? 1.6 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ProfileBanner(
                  background: banner.background,
                  pattern: banner.pattern,
                  height: 52,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(15),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          banner.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontSize: 12,
                            color: selected
                                ? colorScheme.onSurface
                                : theme.textTheme.bodyMedium?.color,
                          ),
                        ),
                      ),
                      if (selected)
                        Icon(
                          Icons.check_rounded,
                          size: 16,
                          color: colorScheme.primary,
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
    }

    if (compact) {
      return Column(
        children: [
          Row(
            children: [
              Expanded(child: buildTile(items[0])),
              const SizedBox(width: 10),
              Expanded(child: buildTile(items[1])),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: buildTile(items[2])),
              const SizedBox(width: 10),
              Expanded(child: buildTile(items[3])),
            ],
          ),
        ],
      );
    }

    return Row(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(child: buildTile(items[i])),
        ],
      ],
    );
  }
}

class ProfileSettingsPage extends StatefulWidget {
  const ProfileSettingsPage({
    required this.uid,
    required this.email,
    required this.onSignOut,
    this.profileRepository,
    this.friendsRepository,
    this.reportsRepository,
    this.settingsStore,
    this.sendPasswordReset,
    this.packageMetadataLoader,
    this.manifestFetcher,
    this.updateService,
    super.key,
  });

  final String uid;
  final String email;
  final Future<void> Function() onSignOut;
  final ProfileDataSource? profileRepository;
  final FriendsDataSource? friendsRepository;
  final SubmittedReportsDataSource? reportsRepository;
  final AppSettingsStore? settingsStore;
  final Future<void> Function(String email)? sendPasswordReset;
  final Future<({String version, int versionCode})> Function()?
  packageMetadataLoader;
  final Future<UpdateManifest> Function()? manifestFetcher;
  final UpdateService? updateService;

  @override
  State<ProfileSettingsPage> createState() => _ProfileSettingsPageState();
}

class _ProfileSettingsPageState extends State<ProfileSettingsPage> {
  static const int _resetCooldownDurationSeconds = 60;

  late final ProfileDataSource _repository;
  late final FriendsDataSource _friendsRepository;
  late final SubmittedReportsDataSource _reportsRepository;
  late final AppSettingsStore _settingsStore;
  late final UpdateService _updateService;

  late Future<PrivateProfileSettings> _settings;
  bool? _publicOverride;
  bool _savingVisibility = false;
  String? _visibilityError;
  String? _preferenceError;

  bool _sendingReset = false;
  int _resetCooldownSeconds = 0;
  Timer? _resetCooldownTimer;
  String? _resetNotice;
  bool _resetNoticeIsError = false;

  String? _appVersion;
  int _appVersionCode = 0;
  bool _checkingUpdate = false;
  String? _updateNotice;
  bool _updateNoticeIsError = false;
  bool _signingOut = false;

  @override
  void initState() {
    super.initState();
    _repository = widget.profileRepository ?? ProfileRepository();
    _friendsRepository = widget.friendsRepository ?? FriendsRepository();
    _reportsRepository = widget.reportsRepository ?? ReportRepository();
    _settingsStore = widget.settingsStore ?? AppSettingsStore.shared;
    _updateService = widget.updateService ?? UpdateService.shared;
    _settingsStore.addListener(_handleSettingsStoreChanged);
    unawaited(_settingsStore.load());
    unawaited(_loadPackageVersion());
    _settings = _loadSettings();
  }

  @override
  void dispose() {
    _resetCooldownTimer?.cancel();
    _resetCooldownTimer = null;
    _settingsStore.removeListener(_handleSettingsStoreChanged);
    super.dispose();
  }

  void _handleSettingsStoreChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<PrivateProfileSettings> _loadSettings() => _repository
      .getOrCreatePrivateSettings(uid: widget.uid, email: widget.email);

  Future<({String version, int versionCode})> _readPackageMetadata() async {
    final loader = widget.packageMetadataLoader;
    if (loader != null) {
      return loader();
    }
    final info = await PackageInfo.fromPlatform();
    return (
      version: info.version,
      versionCode: int.tryParse(info.buildNumber) ?? 0,
    );
  }

  Future<void> _loadPackageVersion() async {
    try {
      final metadata = await _readPackageMetadata();
      if (!mounted) return;
      setState(() {
        _appVersion = metadata.version.trim();
        _appVersionCode = metadata.versionCode;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _appVersion ??= '';
      });
    }
  }

  Future<void> _setVisibility(bool isPublic) async {
    setState(() {
      _savingVisibility = true;
      _visibilityError = null;
    });
    try {
      await _repository.setProfileVisibility(
        uid: widget.uid,
        email: widget.email,
        isPublic: isPublic,
      );
      if (mounted) {
        setState(() => _publicOverride = isPublic);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _visibilityError = _friendlyFirestoreError(error));
      }
    } finally {
      if (mounted) {
        setState(() => _savingVisibility = false);
      }
    }
  }

  Future<void> _updateLocalPreference(Future<void> Function() action) async {
    setState(() => _preferenceError = null);
    try {
      await action();
    } on MissingPluginException {
      // Allow in-memory preference changes in test environments without disk channels.
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _preferenceError =
            'Tercih dosyaya kaydedilemedi. (Kod: ${_errorCode(error)})';
      });
    }
  }

  Future<void> _defaultSendPasswordReset(String email) async {
    final auth = FirebaseAuth.instance;
    try {
      await auth.setLanguageCode('tr');
    } catch (_) {
      // Language preference is best-effort.
    }
    await auth.sendPasswordResetEmail(email: email);
  }

  Future<void> _handlePasswordReset(String rawEmail) async {
    if (_sendingReset || _resetCooldownSeconds > 0) return;
    final cleanEmail = rawEmail.trim();
    if (cleanEmail.isEmpty) {
      setState(() {
        _resetNotice =
            'Doğrulanmış e-posta adresi bulunamadı. (Kod: missing-email)';
        _resetNoticeIsError = true;
      });
      return;
    }

    setState(() {
      _sendingReset = true;
      _resetNotice = null;
      _resetNoticeIsError = false;
    });
    try {
      final sender = widget.sendPasswordReset ?? _defaultSendPasswordReset;
      await sender(cleanEmail);
      if (!mounted) return;
      _startResetCooldown();
      setState(() {
        _sendingReset = false;
        _resetNotice =
            'Şifre sıfırlama bağlantısı $cleanEmail adresine gönderildi. Gelen kutunuzda göremiyorsanız Spam / Gereksiz klasörünü kontrol edin.';
        _resetNoticeIsError = false;
      });
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      final code = error.code.trim().isEmpty ? 'unknown' : error.code.trim();
      setState(() {
        _sendingReset = false;
        _resetNotice = '${authErrorMessage(code)} (Kod: $code)';
        _resetNoticeIsError = true;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _sendingReset = false;
        _resetNotice =
            'Şifre sıfırlama bağlantısı gönderilemedi. (Kod: ${_errorCode(error)})';
        _resetNoticeIsError = true;
      });
    }
  }

  void _startResetCooldown() {
    _resetCooldownTimer?.cancel();
    _resetCooldownSeconds = _resetCooldownDurationSeconds;
    _resetCooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resetCooldownSeconds <= 1) {
        timer.cancel();
        setState(() => _resetCooldownSeconds = 0);
      } else {
        setState(() => _resetCooldownSeconds -= 1);
      }
    });
  }

  Future<void> _checkForUpdates() async {
    if (_checkingUpdate) return;
    setState(() {
      _checkingUpdate = true;
      _updateNotice = null;
      _updateNoticeIsError = false;
    });
    try {
      final metadata = await _readPackageMetadata();
      final fetcher = widget.manifestFetcher ?? _updateService.fetchManifest;
      final manifest = await fetcher();
      if (!mounted) return;
      setState(() {
        _appVersion = metadata.version.trim();
        _appVersionCode = metadata.versionCode;
        _checkingUpdate = false;
      });

      if (manifest.hasNewerVersion(metadata.versionCode)) {
        final mandatory = manifest.requiresMandatoryUpdate(
          metadata.versionCode,
        );
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (gateContext) => UpdateGatePage(
              manifest: manifest,
              mandatory: mandatory,
              currentVersion: metadata.version.trim().isEmpty
                  ? 'bilinmiyor'
                  : metadata.version.trim(),
              service: _updateService,
              onContinue: () => Navigator.of(gateContext).pop(),
            ),
          ),
        );
      } else {
        setState(() {
          _updateNotice = 'Uygulamanız güncel.';
          _updateNoticeIsError = false;
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _checkingUpdate = false;
        _updateNotice =
            'Güncelleme kontrolü başarısız oldu: $error (Kod: ${_errorCode(error)})';
        _updateNoticeIsError = true;
      });
    }
  }

  Future<void> _confirmAndSignOut() async {
    if (_signingOut) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('settings-sign-out-dialog'),
        backgroundColor: PremiumTheme.panel,
        title: const Text('Çıkış yapılsın mı?'),
        content: const Text(
          'Oturumunuz kapatılacak, aktif arama veya sesli oda bağlantılarınız sonlandırılacak.',
        ),
        actions: [
          TextButton(
            key: const Key('settings-sign-out-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            key: const Key('settings-sign-out-confirm'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFF4F7A),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Çıkış Yap'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _signingOut = true);
    try {
      await widget.onSignOut();
      if (mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _signingOut = false;
        _updateNotice =
            'Çıkış işlemi tamamlanamadı. (Kod: ${_errorCode(error)})';
        _updateNoticeIsError = true;
      });
    }
  }

  String _friendlyFirestoreError(Object error) {
    if (error is FirebaseException) {
      final code = error.code.trim().isEmpty ? 'unknown' : error.code.trim();
      final base = error.message?.trim().isNotEmpty == true
          ? error.message!.trim()
          : 'Ayar kaydedilemedi. Bağlantınızı kontrol edin.';
      return '$base (Kod: $code)';
    }
    return 'Ayar kaydedilemedi. Bağlantınızı kontrol edin. (Kod: ${_errorCode(error)})';
  }

  String _errorCode(Object error) {
    if (error is FirebaseException && error.code.trim().isNotEmpty) {
      return error.code.trim();
    }
    if (error is HttpException) return 'http-error';
    if (error is SocketException) return 'network-error';
    if (error is TimeoutException) return 'timeout';
    if (error is FormatException) return 'invalid-format';
    return error.runtimeType.toString();
  }

  String _versionLabel() {
    final version = _appVersion;
    if (version == null) {
      return 'Enano sürümü yükleniyor…';
    }
    if (version.isEmpty) {
      return 'Enano (sürüm bilgisi alınamadı)';
    }
    if (_appVersionCode > 0) {
      return 'Enano v$version (+$_appVersionCode)';
    }
    return 'Enano v$version';
  }

  @override
  Widget build(BuildContext context) => _ProfileScaffold(
    title: 'Ayarlar & Güvenlik',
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
        final effectivePublic = _publicOverride ?? settings.isPublic;
        final resolvedEmail = settings.email.trim().isNotEmpty
            ? settings.email.trim()
            : widget.email.trim();

        return LayoutBuilder(
          builder: (context, constraints) {
            final horizontal = constraints.maxWidth < 520 ? 16.0 : 28.0;
            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(horizontal, 18, horizontal, 32),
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
                            const SettingsSectionHeader(
                              icon: Icons.visibility_outlined,
                              title: 'Gizlilik',
                              subtitle:
                                  'Profil görünürlüğü ve çevrimiçi durum kontrolleri.',
                            ),
                            const SizedBox(height: 12),
                            SwitchListTile.adaptive(
                              key: const Key(
                                'settings-profile-visibility-switch',
                              ),
                              contentPadding: EdgeInsets.zero,
                              value: effectivePublic,
                              onChanged: _savingVisibility
                                  ? null
                                  : _setVisibility,
                              title: Text(
                                effectivePublic
                                    ? 'Herkese açık profil'
                                    : 'Gizli profil',
                              ),
                              subtitle: Text(
                                effectivePublic
                                    ? 'Doğrulanmış kullanıcılar profilinizi ve avatarınızı görebilir.'
                                    : 'Profilinizi ve avatarınızı yalnızca siz görebilirsiniz.',
                              ),
                            ),
                            if (_savingVisibility)
                              const Padding(
                                padding: EdgeInsets.only(bottom: 8),
                                child: LinearProgressIndicator(),
                              ),
                            if (_visibilityError != null) ...[
                              SettingsNoticeBanner(
                                key: const Key('settings-visibility-error'),
                                text: _visibilityError!,
                                isError: true,
                              ),
                              const SizedBox(height: 8),
                            ],
                            Divider(
                              height: 18,
                              color: Colors.white.withValues(alpha: .10),
                            ),
                            SwitchListTile.adaptive(
                              key: const Key(
                                'settings-online-visibility-switch',
                              ),
                              contentPadding: EdgeInsets.zero,
                              value: _settingsStore.showOnlineStatus,
                              onChanged: (value) => unawaited(
                                _updateLocalPreference(
                                  () => _settingsStore.setShowOnlineStatus(
                                    value,
                                  ),
                                ),
                              ),
                              title: const Text(
                                'Çevrimiçi / Son Görülme Göster',
                              ),
                              subtitle: Text(
                                _settingsStore.showOnlineStatus
                                    ? 'Çevrimiçi durumunuz sohbetlerde ve arkadaş listenizde paylaşılır.'
                                    : 'Gizli mod aktif: Yeni çevrimiçi bilgisi gönderilmez.',
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'E-posta ve özel hesap bilgileri herkese açık profil belgesinde tutulmaz.',
                              style: Theme.of(context).textTheme.bodySmall,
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
                            const SettingsSectionHeader(
                              icon: Icons.tune_rounded,
                              title: 'Deneyim & Bildirim Tercihleri',
                              subtitle:
                                  'Cihazınızda yerel olarak saklanan kullanım tercihleri.',
                              accentColor: Color(0xFFB45DFF),
                            ),
                            const SizedBox(height: 12),
                            SwitchListTile.adaptive(
                              key: const Key('settings-haptic-switch'),
                              contentPadding: EdgeInsets.zero,
                              value: _settingsStore.hapticEnabled,
                              onChanged: (value) => unawaited(
                                _updateLocalPreference(
                                  () => _settingsStore.setHapticEnabled(value),
                                ),
                              ),
                              title: const Text(
                                'Dokunsal Geri Bildirim (Titreşim)',
                              ),
                              subtitle: const Text(
                                'Buton ve kart dokunuşlarında hafif titreşim uygular.',
                              ),
                            ),
                            Divider(
                              height: 16,
                              color: Colors.white.withValues(alpha: .10),
                            ),
                            SwitchListTile.adaptive(
                              key: const Key(
                                'settings-in-app-notifications-switch',
                              ),
                              contentPadding: EdgeInsets.zero,
                              value: _settingsStore.inAppNotificationsEnabled,
                              onChanged: (value) => unawaited(
                                _updateLocalPreference(
                                  () => _settingsStore
                                      .setInAppNotificationsEnabled(value),
                                ),
                              ),
                              title: const Text('Uygulama İçi Bildirimler'),
                              subtitle: const Text(
                                'Uygulama içi uyarı tercihini saklar. Anlık bildirim (push) desteği Aşama 17’de eklenecektir.',
                              ),
                            ),
                            if (_preferenceError != null) ...[
                              const SizedBox(height: 8),
                              SettingsNoticeBanner(
                                key: const Key('settings-preference-error'),
                                text: _preferenceError!,
                                isError: true,
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      PremiumGlassPanel(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SettingsSectionHeader(
                              icon: Icons.security_rounded,
                              title: 'Güvenlik & Hesap',
                              subtitle:
                                  'Parola sıfırlama, engellenen kişiler ve rapor geçmişi.',
                              accentColor: PremiumTheme.pink,
                            ),
                            const SizedBox(height: 14),
                            SettingsInfoRow(
                              label: 'E-posta',
                              value: resolvedEmail,
                              trailing: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(
                                    0xFF4ADE80,
                                  ).withValues(alpha: .16),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Text(
                                  'Doğrulandı',
                                  style: TextStyle(
                                    color: Color(0xFF86EFAC),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            SettingsInfoRow(
                              label: 'Firebase UID',
                              value: widget.uid,
                            ),
                            const SizedBox(height: 14),
                            EnanoPressable(
                              enabled:
                                  !_sendingReset && _resetCooldownSeconds == 0,
                              child: OutlinedButton.icon(
                                key: const Key('settings-password-reset-button'),
                                onPressed:
                                    (_sendingReset || _resetCooldownSeconds > 0)
                                    ? null
                                    : () => unawaited(
                                        _handlePasswordReset(resolvedEmail),
                                      ),
                                icon: _sendingReset
                                    ? const SizedBox.square(
                                        dimension: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.lock_reset_rounded),
                                label: Text(
                                  _resetCooldownSeconds > 0
                                      ? 'Tekrar gönder (${_resetCooldownSeconds}s)'
                                      : 'Şifre Sıfırlama Bağlantısı Gönder',
                                ),
                              ),
                            ),
                            if (_resetNotice != null) ...[
                              const SizedBox(height: 10),
                              SettingsNoticeBanner(
                                key: const Key('settings-password-reset-notice'),
                                text: _resetNotice!,
                                isError: _resetNoticeIsError,
                                isSuccess: !_resetNoticeIsError,
                              ),
                            ],
                            const SizedBox(height: 14),
                            SettingsActionTile(
                              key: const Key('settings-blocked-users-tile'),
                              icon: Icons.block_rounded,
                              title: 'Engellenen Kullanıcılar',
                              subtitle:
                                  'Engellediğiniz kişileri görüntüleyin ve tek dokunuşla kaldırın.',
                              accentColor: const Color(0xFFFF718A),
                              onTap: () => unawaited(
                                showBlockedUsersSheet(
                                  context: context,
                                  currentUid: widget.uid,
                                  friendsRepository: _friendsRepository,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            SettingsActionTile(
                              key: const Key('settings-submitted-reports-tile'),
                              icon: Icons.flag_outlined,
                              title: 'Gönderdiğim Raporlar',
                              subtitle:
                                  'İlettiğiniz güvenlik bildirimlerini ve tarihlerini inceleyin.',
                              accentColor: PremiumTheme.pink,
                              onTap: () => unawaited(
                                showSubmittedReportsSheet(
                                  context: context,
                                  currentUid: widget.uid,
                                  reportsRepository: _reportsRepository,
                                ),
                              ),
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
                            const SettingsSectionHeader(
                              icon: Icons.system_update_rounded,
                              title: 'Uygulama & Güncelleme',
                              subtitle:
                                  'Yüklü sürüm bilgisi, güncelleme denetimi ve oturum.',
                            ),
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: .04),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: .10),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const EnanoLogoMark(size: 30),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      _versionLabel(),
                                      key: const Key('settings-app-version-text'),
                                      style: const TextStyle(
                                        color: Color(0xFFF4F5FF),
                                        fontWeight: FontWeight.w600,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            EnanoPressable(
                              enabled: !_checkingUpdate,
                              child: OutlinedButton.icon(
                                key: const Key('settings-check-update-button'),
                                onPressed: _checkingUpdate
                                    ? null
                                    : () => unawaited(_checkForUpdates()),
                                icon: _checkingUpdate
                                    ? const SizedBox.square(
                                        dimension: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.refresh_rounded),
                                label: Text(
                                  _checkingUpdate
                                      ? 'Kontrol ediliyor…'
                                      : 'Güncellemeyi Kontrol Et',
                                ),
                              ),
                            ),
                            if (_updateNotice != null) ...[
                              const SizedBox(height: 10),
                              SettingsNoticeBanner(
                                key: const Key('settings-update-status-notice'),
                                text: _updateNotice!,
                                isError: _updateNoticeIsError,
                                isSuccess: !_updateNoticeIsError,
                              ),
                            ],
                            const SizedBox(height: 16),
                            Divider(
                              height: 1,
                              color: Colors.white.withValues(alpha: .10),
                            ),
                            const SizedBox(height: 16),
                            EnanoPressable(
                              enabled: !_signingOut,
                              child: OutlinedButton.icon(
                                key: const Key('settings-sign-out-button'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFFFF8AA1),
                                  side: BorderSide(
                                    color: const Color(
                                      0xFFFF4F7A,
                                    ).withValues(alpha: .45),
                                  ),
                                ),
                                onPressed: _signingOut
                                    ? null
                                    : () => unawaited(_confirmAndSignOut()),
                                icon: _signingOut
                                    ? const SizedBox.square(
                                        dimension: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.logout_rounded),
                                label: Text(
                                  _signingOut
                                      ? 'Çıkış yapılıyor…'
                                      : 'Çıkış Yap',
                                ),
                              ),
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
  const _ProfileScaffold({
    required this.title,
    required this.child,
    this.actions,
  });

  final String title;
  final Widget child;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) => Theme(
    data: PremiumTheme.darkTheme,
    child: Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: Text(title), actions: actions),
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
            Icon(
              Icons.cloud_off_rounded,
              color: Theme.of(context).colorScheme.secondary,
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
            Icon(
              Icons.person_outline_rounded,
              color: Theme.of(context).colorScheme.primary,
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
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final accent = isError ? colorScheme.error : colorScheme.primary;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: .10),
        border: Border.all(color: accent.withValues(alpha: .35)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style: TextStyle(color: isError ? accent : colorScheme.onSurface),
      ),
    );
  }
}

void _openEdit(BuildContext context, String uid) {
  Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => ProfileEditPage(uid: uid)));
}

class _StripLeadingAtFormatter extends TextInputFormatter {
  const _StripLeadingAtFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final cleaned = newValue.text.replaceFirst(RegExp(r'^@+'), '');
    if (cleaned == newValue.text) return newValue;
    final removed = newValue.text.length - cleaned.length;
    final nextOffset = (newValue.selection.extentOffset - removed).clamp(
      0,
      cleaned.length,
    );
    return TextEditingValue(
      text: cleaned,
      selection: TextSelection.collapsed(offset: nextOffset),
    );
  }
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
