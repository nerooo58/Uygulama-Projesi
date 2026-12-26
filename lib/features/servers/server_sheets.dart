import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/premium_theme.dart';
import '../chat/chat_model.dart';
import '../profile/profile_image.dart';
import '../profile/profile_model.dart';
import '../profile/report_user_sheet.dart';
import 'server_model.dart';
import 'server_widgets.dart';

BoxDecoration _sheetHandleDecoration() => BoxDecoration(
  color: const Color(0x40FFFFFF),
  borderRadius: BorderRadius.circular(2),
);

Widget _sheetHandle() => Center(
  child: Container(
    width: 38,
    height: 4,
    margin: const EdgeInsets.only(bottom: 14),
    decoration: _sheetHandleDecoration(),
  ),
);

Future<ServerRecord?> showCreateServerSheet({
  required BuildContext context,
  required String ownerUid,
  required ServerDataSource repository,
}) => showModalBottomSheet<ServerRecord>(
  context: context,
  isScrollControlled: true,
  backgroundColor: const Color(0xF711152D),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: (_) => CreateServerSheet(
    ownerUid: ownerUid,
    repository: repository,
  ),
);

class CreateServerSheet extends StatefulWidget {
  const CreateServerSheet({
    required this.ownerUid,
    required this.repository,
    super.key,
  });

  final String ownerUid;
  final ServerDataSource repository;

  @override
  State<CreateServerSheet> createState() => _CreateServerSheetState();
}

class _CreateServerSheetState extends State<CreateServerSheet> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _descController = TextEditingController();
  String _iconKey = ServerIconCatalog.defaultKey;
  String _colorKey = ServerColorCatalog.defaultKey;
  int? _usedQuota;
  bool _isSubmitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_loadQuota());
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  Future<void> _loadQuota() async {
    try {
      final ids = await widget.repository.getCreatedServerIds(widget.ownerUid);
      if (!mounted) return;
      setState(() => _usedQuota = ids.length);
    } catch (_) {
      // Quota check also runs inside createServer().
    }
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    final name = _nameController.text.trim();
    if (name.length < ServerLimits.minServerNameLength ||
        name.length > ServerLimits.maxServerNameLength) {
      setState(() => _error = 'Sunucu adı 2 ile 40 karakter arasında olmalıdır.');
      return;
    }
    setState(() {
      _isSubmitting = true;
      _error = null;
    });
    try {
      final created = await widget.repository.createServer(
        ownerUid: widget.ownerUid,
        name: name,
        iconKey: _iconKey,
        colorKey: _colorKey,
        description: _descController.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop(created);
    } on ServerOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _error = error.diagnosticMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _error = 'Sunucu oluşturulamadı. Lütfen tekrar deneyin.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final quotaFull =
        _usedQuota != null && _usedQuota! >= ServerLimits.maxCreatedServers;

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
                _sheetHandle(),
                Row(
                  children: [
                    ServerIconBadge(
                      iconKey: _iconKey,
                      colorKey: _colorKey,
                      size: 46,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Sunucu Oluştur',
                            style: TextStyle(
                              color: Color(0xFFF4F5FF),
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            _usedQuota == null
                                ? 'En fazla 3 sunucu oluşturabilirsiniz.'
                                : 'Oluşturulan sunucu hakkı: $_usedQuota/${ServerLimits.maxCreatedServers}',
                            key: const Key('create-server-quota-text'),
                            style: TextStyle(
                              color: quotaFull
                                  ? const Color(0xFFFF718A)
                                  : PremiumTheme.mutedText,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  key: const Key('create-server-name-input'),
                  controller: _nameController,
                  enabled: !_isSubmitting && !quotaFull,
                  maxLength: ServerLimits.maxServerNameLength,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Sunucu adı',
                    hintText: 'Örn: Gece Takımı',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('create-server-desc-input'),
                  controller: _descController,
                  enabled: !_isSubmitting && !quotaFull,
                  maxLength: ServerLimits.maxDescriptionLength,
                  decoration: const InputDecoration(
                    labelText: 'Açıklama (isteğe bağlı)',
                    hintText: 'Kısa bir sunucu açıklaması',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Oyun İkonu',
                  style: TextStyle(
                    color: Color(0xFFE6E9F8),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final option in ServerIconCatalog.options)
                      _IconPickerChip(
                        key: Key('server-icon-${option.key}'),
                        option: option,
                        colorOption: ServerColorCatalog.resolve(_colorKey),
                        selected: _iconKey == option.key,
                        onTap: () => setState(() => _iconKey = option.key),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                const Text(
                  'Tema Rengi',
                  style: TextStyle(
                    color: Color(0xFFE6E9F8),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    for (final option in ServerColorCatalog.options)
                      _ColorSwatchButton(
                        key: Key('server-color-${option.key}'),
                        option: option,
                        selected: _colorKey == option.key,
                        onTap: () => setState(() => _colorKey = option.key),
                      ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    key: const Key('create-server-error'),
                    style: const TextStyle(
                      color: Color(0xFFFF8AA1),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                PremiumGradientButton(
                  onPressed: (_isSubmitting || quotaFull) ? null : _submit,
                  child: _isSubmitting
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: PremiumTheme.midnight,
                          ),
                        )
                      : const Text('Sunucu Oluştur (#genel ile başla)'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<ServerRecord?> showJoinServerSheet({
  required BuildContext context,
  required String currentUid,
  required ServerDataSource repository,
  String initialCode = '',
}) => showModalBottomSheet<ServerRecord>(
  context: context,
  isScrollControlled: true,
  backgroundColor: const Color(0xF711152D),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: (_) => JoinServerSheet(
    currentUid: currentUid,
    repository: repository,
    initialCode: initialCode,
  ),
);

class JoinServerSheet extends StatefulWidget {
  const JoinServerSheet({
    required this.currentUid,
    required this.repository,
    this.initialCode = '',
    super.key,
  });

  final String currentUid;
  final ServerDataSource repository;
  final String initialCode;

  @override
  State<JoinServerSheet> createState() => _JoinServerSheetState();
}

class _JoinServerSheetState extends State<JoinServerSheet> {
  late final TextEditingController _codeController;
  PublicServerInvitePreview? _preview;
  bool _isLoading = false;
  bool _isJoining = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _codeController = TextEditingController(text: widget.initialCode);
    if (widget.initialCode.trim().isNotEmpty) {
      unawaited(_lookup());
    }
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _error = null;
      _preview = null;
    });
    try {
      final preview = await widget.repository.previewInvite(_codeController.text);
      if (!mounted) return;
      setState(() {
        _preview = preview;
        _isLoading = false;
      });
    } on ServerOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = error.diagnosticMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = 'Davet bilgisi alınamadı.';
      });
    }
  }

  Future<void> _join() async {
    final preview = _preview;
    if (preview == null || _isJoining) return;
    setState(() {
      _isJoining = true;
      _error = null;
    });
    try {
      final server = await widget.repository.joinByInvite(
        uid: widget.currentUid,
        preview: preview,
      );
      if (!mounted) return;
      Navigator.of(context).pop(server);
    } on ServerOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isJoining = false;
        _error = error.diagnosticMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isJoining = false;
        _error = 'Sunucuya katılınamadı.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final preview = _preview;

    return Theme(
      data: PremiumTheme.darkTheme,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(18, 10, 18, 18 + bottomInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sheetHandle(),
              const Text(
                'Davet Kodu ile Katıl',
                style: TextStyle(
                  color: Color(0xFFF4F5FF),
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                '24 saatlik davet bağlantısını (enano://invite/KOD) veya kodu girin.',
                style: TextStyle(color: PremiumTheme.mutedText, fontSize: 12.5),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('join-server-code-input'),
                      controller: _codeController,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        hintText: 'enano://invite/ABC12345',
                      ),
                      onSubmitted: (_) => unawaited(_lookup()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    key: const Key('join-server-preview-button'),
                    onPressed: _isLoading ? null : () => unawaited(_lookup()),
                    child: _isLoading
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Kontrol et'),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  key: const Key('join-server-error'),
                  style: const TextStyle(
                    color: Color(0xFFFF8AA1),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (preview != null) ...[
                const SizedBox(height: 16),
                Container(
                  key: const Key('join-server-preview-card'),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xD91A1F38),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: preview.colorOption.primary.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          ServerIconBadge(
                            iconKey: preview.iconKey,
                            colorKey: preview.colorKey,
                            size: 50,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  preview.serverName,
                                  style: const TextStyle(
                                    color: Color(0xFFF4F5FF),
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  '${preview.memberCount} üye • ${formatRemainingDuration(preview.expiresAt.difference(DateTime.now()))}',
                                  style: const TextStyle(
                                    color: PremiumTheme.mutedText,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _isJoining
                                  ? null
                                  : () => Navigator.of(context).pop(),
                              child: const Text('Vazgeç'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: PremiumGradientButton(
                              onPressed: _isJoining ? null : _join,
                              child: _isJoining
                                  ? const SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: PremiumTheme.midnight,
                                      ),
                                    )
                                  : const Text('Katıl'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showChannelEditorSheet({
  required BuildContext context,
  required ServerRecord server,
  required String actorUid,
  required List<ServerChannelRecord> allChannels,
  required List<ServerRoleRecord> roles,
  required ServerDataSource repository,
  ServerChannelRecord? existingChannel,
  ServerChannelType initialType = ServerChannelType.text,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: const Color(0xF711152D),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: (_) => _ChannelEditorSheet(
    server: server,
    actorUid: actorUid,
    allChannels: allChannels,
    roles: roles,
    repository: repository,
    existingChannel: existingChannel,
    initialType: initialType,
  ),
);

class _ChannelEditorSheet extends StatefulWidget {
  const _ChannelEditorSheet({
    required this.server,
    required this.actorUid,
    required this.allChannels,
    required this.roles,
    required this.repository,
    this.existingChannel,
    this.initialType = ServerChannelType.text,
  });

  final ServerRecord server;
  final String actorUid;
  final List<ServerChannelRecord> allChannels;
  final List<ServerRoleRecord> roles;
  final ServerDataSource repository;
  final ServerChannelRecord? existingChannel;
  final ServerChannelType initialType;

  @override
  State<_ChannelEditorSheet> createState() => _ChannelEditorSheetState();
}

class _ChannelEditorSheetState extends State<_ChannelEditorSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _topicController;
  late ServerChannelType _type;
  late ChannelAccessMode _accessMode;
  late Set<String> _allowedRoleIds;
  late int _slowmodeSeconds;
  late int _retentionSeconds;
  bool _isSaving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingChannel;
    _nameController = TextEditingController(text: existing?.name ?? '');
    _topicController = TextEditingController(text: existing?.topic ?? '');
    _type = existing?.type ?? widget.initialType;
    _accessMode = existing?.accessMode ?? ChannelAccessMode.everyone;
    _allowedRoleIds = Set<String>.from(existing?.allowedRoleIds ?? const []);
    _slowmodeSeconds = existing?.slowmodeSeconds ?? 0;
    _retentionSeconds = existing?.retentionSeconds ?? 0;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _topicController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final rawName = _nameController.text.trim();
    final cleanName = _type == ServerChannelType.text
        ? normalizeChannelName(rawName)
        : rawName;
    if (cleanName.length < ServerLimits.minChannelNameLength ||
        cleanName.length > ServerLimits.maxChannelNameLength) {
      setState(() => _error = 'Kanal adı 2 ile 24 karakter arasında olmalıdır.');
      return;
    }
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      final existing = widget.existingChannel;
      if (existing == null) {
        await widget.repository.createChannel(
          serverId: widget.server.id,
          createdByUid: widget.actorUid,
          name: cleanName,
          topic: _topicController.text.trim(),
          type: _type,
          order: widget.allChannels.length,
          accessMode: _accessMode,
          allowedRoleIds: _allowedRoleIds.toList(growable: false),
          slowmodeSeconds: _slowmodeSeconds,
          retentionSeconds: _retentionSeconds,
        );
      } else {
        await widget.repository.updateChannel(
          serverId: widget.server.id,
          channel: existing,
          name: cleanName,
          topic: _topicController.text.trim(),
          type: _type,
          order: existing.order,
          accessMode: _accessMode,
          allowedRoleIds: _allowedRoleIds.toList(growable: false),
          slowmodeSeconds: _slowmodeSeconds,
          retentionSeconds: _retentionSeconds,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop();
    } on ServerOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _error = error.diagnosticMessage;
      });
    }
  }

  Future<void> _move(int delta) async {
    final existing = widget.existingChannel;
    if (existing == null || _isSaving) return;
    final sameType = widget.allChannels
        .where((c) => c.type == existing.type)
        .toList(growable: false);
    final idx = sameType.indexWhere((c) => c.id == existing.id);
    final targetIdx = idx + delta;
    if (idx < 0 || targetIdx < 0 || targetIdx >= sameType.length) return;
    setState(() => _isSaving = true);
    try {
      await widget.repository.reorderChannels(
        serverId: widget.server.id,
        first: existing,
        second: sameType[targetIdx],
      );
      if (!mounted) return;
      Navigator.of(context).pop();
    } on ServerOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _error = error.diagnosticMessage;
      });
    }
  }

  Future<void> _confirmDelete() async {
    final existing = widget.existingChannel;
    if (existing == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: PremiumTheme.panel,
        title: const Text('Kanalı Sil'),
        content: Text(
          '"${existing.name}" kanalı ve ayarları silinecek. Emin misiniz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text(
              'Sil',
              style: TextStyle(color: Color(0xFFFF718A)),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _isSaving = true);
    try {
      await widget.repository.deleteChannel(
        serverId: widget.server.id,
        channelId: existing.id,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
    } on ServerOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _error = error.diagnosticMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final existing = widget.existingChannel;
    final sameType = existing == null
        ? const <ServerChannelRecord>[]
        : widget.allChannels
              .where((c) => c.type == existing.type)
              .toList(growable: false);
    final idx = existing == null
        ? -1
        : sameType.indexWhere((c) => c.id == existing.id);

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
                _sheetHandle(),
                Text(
                  existing == null ? 'Yeni Kanal Oluştur' : 'Kanalı Düzenle',
                  style: const TextStyle(
                    color: Color(0xFFF4F5FF),
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                if (existing == null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: SegmentedButton<ServerChannelType>(
                      segments: const [
                        ButtonSegment(
                          value: ServerChannelType.text,
                          label: Text('Sohbet'),
                          icon: Icon(Icons.tag_rounded, size: 17),
                        ),
                        ButtonSegment(
                          value: ServerChannelType.voice,
                          label: Text('Ses'),
                          icon: Icon(Icons.volume_up_rounded, size: 17),
                        ),
                      ],
                      selected: <ServerChannelType>{_type},
                      onSelectionChanged: (sel) =>
                          setState(() => _type = sel.first),
                    ),
                  ),
                TextField(
                  key: const Key('channel-editor-name-input'),
                  controller: _nameController,
                  maxLength: ServerLimits.maxChannelNameLength,
                  decoration: InputDecoration(
                    labelText: 'Kanal adı (2-24 karakter)',
                    hintText: _type == ServerChannelType.text
                        ? 'genel-sohbet'
                        : 'Takım Odası 1',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('channel-editor-topic-input'),
                  controller: _topicController,
                  maxLength: ServerLimits.maxTopicLength,
                  decoration: const InputDecoration(
                    labelText: 'Kanal açıklaması / konusu',
                    counterText: '',
                  ),
                ),
                if (_type == ServerChannelType.text) ...[
                  const SizedBox(height: 14),
                  const Text(
                    'Erişim İzni',
                    style: TextStyle(
                      color: Color(0xFFE6E9F8),
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final mode in ChannelAccessMode.values)
                        ChoiceChip(
                          label: Text(mode.label),
                          selected: _accessMode == mode,
                          onSelected: (_) => setState(() => _accessMode = mode),
                        ),
                    ],
                  ),
                  if (_accessMode == ChannelAccessMode.roles) ...[
                    const SizedBox(height: 8),
                    for (final role in widget.roles)
                      CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: ServerRoleBadge(role: role),
                        value: _allowedRoleIds.contains(role.id),
                        onChanged: (checked) {
                          setState(() {
                            if (checked == true) {
                              _allowedRoleIds.add(role.id);
                            } else {
                              _allowedRoleIds.remove(role.id);
                            }
                          });
                        },
                      ),
                  ],
                  const SizedBox(height: 12),
                  const Text(
                    'Slowmode (Yavaş mod)',
                    style: TextStyle(
                      color: Color(0xFFE6E9F8),
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final opt in MessageSlowmodeOption.values)
                        ChoiceChip(
                          label: Text(opt.label),
                          selected: _slowmodeSeconds == opt.seconds,
                          onSelected: (_) =>
                              setState(() => _slowmodeSeconds = opt.seconds),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Mesaj Temizlenme Süresi',
                    style: TextStyle(
                      color: Color(0xFFE6E9F8),
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final opt in MessageRetentionOption.values)
                        ChoiceChip(
                          label: Text(opt.label),
                          selected: _retentionSeconds == opt.seconds,
                          onSelected: (_) =>
                              setState(() => _retentionSeconds = opt.seconds),
                        ),
                    ],
                  ),
                ],
                if (existing != null && sameType.length > 1) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: (idx > 0 && !_isSaving)
                              ? () => unawaited(_move(-1))
                              : null,
                          icon: const Icon(Icons.arrow_upward_rounded, size: 17),
                          label: const Text('Yukarı'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: (idx >= 0 &&
                                  idx < sameType.length - 1 &&
                                  !_isSaving)
                              ? () => unawaited(_move(1))
                              : null,
                          icon: const Icon(
                            Icons.arrow_downward_rounded,
                            size: 17,
                          ),
                          label: const Text('Aşağı'),
                        ),
                      ),
                    ],
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    style: const TextStyle(
                      color: Color(0xFFFF8AA1),
                      fontSize: 12.5,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                PremiumGradientButton(
                  onPressed: _isSaving ? null : _save,
                  child: Text(existing == null ? 'Oluştur' : 'Kaydet'),
                ),
                if (existing != null) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    key: const Key('channel-editor-delete-button'),
                    onPressed: _isSaving ? null : () => unawaited(_confirmDelete()),
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      color: Color(0xFFFF718A),
                    ),
                    label: const Text(
                      'Kanalı sil',
                      style: TextStyle(color: Color(0xFFFF718A)),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showInviteManagerSheet({
  required BuildContext context,
  required ServerRecord server,
  required String currentUid,
  required bool canManageInvites,
  required ServerDataSource repository,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: const Color(0xF711152D),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: (_) => _InviteManagerSheet(
    server: server,
    currentUid: currentUid,
    canManageInvites: canManageInvites,
    repository: repository,
  ),
);

class _InviteManagerSheet extends StatefulWidget {
  const _InviteManagerSheet({
    required this.server,
    required this.currentUid,
    required this.canManageInvites,
    required this.repository,
  });

  final ServerRecord server;
  final String currentUid;
  final bool canManageInvites;
  final ServerDataSource repository;

  @override
  State<_InviteManagerSheet> createState() => _InviteManagerSheetState();
}

class _InviteManagerSheetState extends State<_InviteManagerSheet> {
  bool _isCreating = false;
  String? _error;

  Future<void> _createInvite() async {
    if (_isCreating) return;
    setState(() {
      _isCreating = true;
      _error = null;
    });
    try {
      final invite = await widget.repository.createInvite(
        server: widget.server,
        createdByUid: widget.currentUid,
      );
      if (!mounted) return;
      unawaited(Clipboard.setData(ClipboardData(text: invite.inviteLink)));
      setState(() => _isCreating = false);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text('24 saatlik davet bağlantısı oluşturuldu ve kopyalandı.'),
        ),
      );
    } on ServerOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isCreating = false;
        _error = error.diagnosticMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: PremiumTheme.darkTheme,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sheetHandle(),
              const Text(
                '24 Saatlik Davet Bağlantıları',
                style: TextStyle(
                  color: Color(0xFFF4F5FF),
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Oluşturulan davetler 24 saat boyunca geçerlidir ve istendiğinde iptal edilebilir.',
                style: TextStyle(color: PremiumTheme.mutedText, fontSize: 12.5),
              ),
              if (!widget.canManageInvites) ...[
                const SizedBox(height: 16),
                const Text(
                  'Davet oluşturmak veya yönetmek için "Davet oluştur" yetkisine sahip olmanız gerekir.',
                  style: TextStyle(color: PremiumTheme.mutedText, fontSize: 13),
                ),
              ] else ...[
                const SizedBox(height: 14),
                PremiumGradientButton(
                  onPressed: _isCreating ? null : _createInvite,
                  child: _isCreating
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: PremiumTheme.midnight,
                          ),
                        )
                      : const Text('Yeni Davet Oluştur'),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: const TextStyle(
                      color: Color(0xFFFF8AA1),
                      fontSize: 12.5,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Flexible(
                  child: StreamBuilder<List<ServerInviteRecord>>(
                    stream: widget.repository.watchInvites(widget.server.id),
                    builder: (context, snap) {
                      final invites = snap.data ?? const <ServerInviteRecord>[];
                      if (invites.isEmpty) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Text(
                            'Henüz davet bağlantısı oluşturulmadı.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: PremiumTheme.mutedText),
                          ),
                        );
                      }
                      final now = DateTime.now();
                      return ListView.separated(
                        shrinkWrap: true,
                        itemCount: invites.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final invite = invites[idx];
                          final active = invite.isActiveAt(now);
                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xB8181D35),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: active
                                    ? const Color(0x4D55E6E0)
                                    : const Color(0x26FFFFFF),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        invite.code.isEmpty
                                            ? 'Davet'
                                            : invite.inviteLink,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: active
                                              ? const Color(0xFFF4F5FF)
                                              : PremiumTheme.mutedText,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13,
                                        ),
                                      ),
                                      Text(
                                        invite.revoked
                                            ? 'İptal edildi'
                                            : formatRemainingDuration(
                                                invite.expiresAt.difference(now),
                                              ),
                                        style: TextStyle(
                                          color: active
                                              ? PremiumTheme.cyan
                                              : const Color(0xFFFF8AA1),
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (active && invite.code.isNotEmpty)
                                  IconButton(
                                    tooltip: 'Kopyala',
                                    onPressed: () {
                                      unawaited(
                                        Clipboard.setData(
                                          ClipboardData(text: invite.inviteLink),
                                        ),
                                      );
                                      ScaffoldMessenger.maybeOf(context)
                                          ?.showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                'Davet bağlantısı kopyalandı.',
                                              ),
                                            ),
                                          );
                                    },
                                    icon: const Icon(
                                      Icons.copy_rounded,
                                      size: 18,
                                      color: PremiumTheme.cyan,
                                    ),
                                  ),
                                if (active)
                                  IconButton(
                                    tooltip: 'İptal et',
                                    onPressed: () async {
                                      try {
                                        await widget.repository.revokeInvite(
                                          serverId: widget.server.id,
                                          invite: invite,
                                        );
                                      } on ServerOperationException catch (error) {
                                        if (!mounted) return;
                                        setState(
                                          () => _error = error.diagnosticMessage,
                                        );
                                      }
                                    },
                                    icon: const Icon(
                                      Icons.block_rounded,
                                      size: 18,
                                      color: Color(0xFFFF718A),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showMembersSheet({
  required BuildContext context,
  required ServerRecord server,
  required List<ServerMemberRecord> members,
  required List<ServerRoleRecord> roles,
  required ServerPermissionSet permissions,
  required ServerDataSource repository,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: const Color(0xF711152D),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: (_) => _MembersSheet(
    server: server,
    members: members,
    roles: roles,
    permissions: permissions,
    repository: repository,
  ),
);

class _MembersSheet extends StatelessWidget {
  const _MembersSheet({
    required this.server,
    required this.members,
    required this.roles,
    required this.permissions,
    required this.repository,
  });

  final ServerRecord server;
  final List<ServerMemberRecord> members;
  final List<ServerRoleRecord> roles;
  final ServerPermissionSet permissions;
  final ServerDataSource repository;

  ServerRoleRecord? _roleFor(ServerMemberRecord member) {
    if (member.uid == server.ownerUid ||
        member.roleId == ServerLimits.ownerRoleId) {
      return ServerRoleRecord.ownerBadgeRole;
    }
    for (final r in roles) {
      if (r.id == member.roleId) return r;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: PremiumTheme.darkTheme,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sheetHandle(),
              Text(
                'Üyeler (${members.length})',
                style: const TextStyle(
                  color: Color(0xFFF4F5FF),
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: members.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (ctx, idx) {
                    final member = members[idx];
                    final role = _roleFor(member);
                    final isOwnerMember = member.uid == server.ownerUid ||
                        member.roleId == ServerLimits.ownerRoleId;
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xB8181D35),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0x22FFFFFF)),
                      ),
                      child: Row(
                        children: [
                          ProfileAvatar(
                            character:
                                member.profile?.avatarCharacter ??
                                ProfileAvatarCatalog.defaultCharacter,
                            background:
                                member.profile?.avatarBackground ??
                                ProfileAvatarCatalog.defaultBackground,
                            pattern:
                                member.profile?.avatarPattern ??
                                ProfileAvatarCatalog.defaultPattern,
                            badge:
                                member.profile?.profileBadge ??
                                ProfileAvatarCatalog.defaultBadge,
                            photoUrl: member.profile?.photoUrl,
                            size: 38,
                            circular: true,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        member.displayName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Color(0xFFF4F5FF),
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    if (role != null) ...[
                                      const SizedBox(width: 6),
                                      ServerRoleBadge(
                                        role: role,
                                        compact: true,
                                      ),
                                    ],
                                  ],
                                ),
                                if (member.profile?.username?.isNotEmpty ==
                                    true)
                                  Text(
                                    '@${member.profile!.username!}',
                                    style: const TextStyle(
                                      color: PremiumTheme.mutedText,
                                      fontSize: 11.5,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (!isOwnerMember &&
                              permissions.canManageRoles &&
                              roles.isNotEmpty)
                            PopupMenuButton<String>(
                              tooltip: 'Ünvan ata',
                              icon: const Icon(
                                Icons.badge_outlined,
                                size: 19,
                                color: PremiumTheme.cyan,
                              ),
                              onSelected: (roleId) async {
                                final messenger = ScaffoldMessenger.maybeOf(ctx);
                                try {
                                  await repository.assignMemberRole(
                                    serverId: server.id,
                                    memberUid: member.uid,
                                    roleId: roleId,
                                  );
                                } on ServerOperationException catch (error) {
                                  messenger?.showSnackBar(
                                    SnackBar(
                                      content: Text(error.diagnosticMessage),
                                    ),
                                  );
                                }
                              },
                              itemBuilder: (_) => [
                                for (final r in roles)
                                  PopupMenuItem<String>(
                                    value: r.id,
                                    child: Text(r.name),
                                  ),
                              ],
                            ),
                          if (!isOwnerMember && permissions.canManageMembers)
                            IconButton(
                              tooltip: 'Sunucudan çıkar',
                              icon: const Icon(
                                Icons.person_remove_outlined,
                                size: 19,
                                color: Color(0xFFFF718A),
                              ),
                              onPressed: () async {
                                final messenger = ScaffoldMessenger.maybeOf(ctx);
                                try {
                                  await repository.kickMember(
                                    serverId: server.id,
                                    memberUid: member.uid,
                                    currentMemberCount: server.memberCount,
                                  );
                                  if (ctx.mounted) {
                                    Navigator.of(ctx).pop();
                                  }
                                } on ServerOperationException catch (error) {
                                  messenger?.showSnackBar(
                                    SnackBar(
                                      content: Text(error.diagnosticMessage),
                                    ),
                                  );
                                }
                              },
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
    );
  }
}

Future<void> showRolesManagerSheet({
  required BuildContext context,
  required ServerRecord server,
  required String actorUid,
  required List<ServerRoleRecord> roles,
  required ServerDataSource repository,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: const Color(0xF711152D),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: (_) => _RolesManagerSheet(
    server: server,
    actorUid: actorUid,
    roles: roles,
    repository: repository,
  ),
);

class _RolesManagerSheet extends StatefulWidget {
  const _RolesManagerSheet({
    required this.server,
    required this.actorUid,
    required this.roles,
    required this.repository,
  });

  final ServerRecord server;
  final String actorUid;
  final List<ServerRoleRecord> roles;
  final ServerDataSource repository;

  @override
  State<_RolesManagerSheet> createState() => _RolesManagerSheetState();
}

class _RolesManagerSheetState extends State<_RolesManagerSheet> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _priorityController = TextEditingController(
    text: '10',
  );
  ServerRoleRecord? _editing;
  String _colorKey = 'violet';
  final Set<String> _selectedPerms = <String>{};
  bool _isSaving = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _priorityController.dispose();
    super.dispose();
  }

  void _startEdit(ServerRoleRecord? role) {
    setState(() {
      _editing = role;
      _error = null;
      _nameController.text = role?.name ?? '';
      _priorityController.text = '${role?.priority ?? 10}';
      _colorKey = role?.colorKey ?? 'violet';
      _selectedPerms
        ..clear()
        ..addAll(role?.permissions ?? const <String>[]);
    });
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Ünvan adı boş olamaz.');
      return;
    }
    final priority = int.tryParse(_priorityController.text.trim()) ?? 0;
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      final editing = _editing;
      if (editing == null) {
        await widget.repository.createRole(
          serverId: widget.server.id,
          createdByUid: widget.actorUid,
          name: name,
          colorKey: _colorKey,
          priority: priority,
          permissions: _selectedPerms.toList(growable: false),
        );
      } else {
        await widget.repository.updateRole(
          serverId: widget.server.id,
          role: editing,
          name: name,
          colorKey: _colorKey,
          priority: priority,
          permissions: _selectedPerms.toList(growable: false),
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop();
    } on ServerOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _error = error.diagnosticMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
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
                _sheetHandle(),
                const Text(
                  'Özel Ünvanlar',
                  style: TextStyle(
                    color: Color(0xFFF4F5FF),
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ActionChip(
                      label: const Text('+ Yeni ünvan'),
                      onPressed: () => _startEdit(null),
                    ),
                    for (final role in widget.roles)
                      InputChip(
                        label: Text(role.name),
                        selected: _editing?.id == role.id,
                        onPressed: () => _startEdit(role),
                        onDeleted: role.id == ServerLimits.defaultMemberRoleId
                            ? null
                            : () async {
                                try {
                                  await widget.repository.deleteRole(
                                    serverId: widget.server.id,
                                    roleId: role.id,
                                  );
                                } on ServerOperationException catch (error) {
                                  if (!mounted) return;
                                  setState(
                                    () => _error = error.diagnosticMessage,
                                  );
                                }
                              },
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _nameController,
                  maxLength: ServerLimits.maxRoleNameLength,
                  decoration: const InputDecoration(
                    labelText: 'Ünvan adı',
                    hintText: 'Örn: Mod, Kaptan',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _priorityController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Öncelik sırası (Devir için yüksek olan önce gelir)',
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  children: [
                    for (final option in ServerColorCatalog.options)
                      _ColorSwatchButton(
                        option: option,
                        selected: _colorKey == option.key,
                        onTap: () => setState(() => _colorKey = option.key),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  'Yetkiler (7 Temel İzin)',
                  style: TextStyle(
                    color: Color(0xFFE6E9F8),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                for (final perm in ServerPermission.values)
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(perm.label),
                    subtitle: Text(
                      perm.description,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    value: _selectedPerms.contains(perm.firestoreKey),
                    onChanged: (enabled) {
                      setState(() {
                        if (enabled) {
                          _selectedPerms.add(perm.firestoreKey);
                        } else {
                          _selectedPerms.remove(perm.firestoreKey);
                        }
                      });
                    },
                  ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: const TextStyle(color: Color(0xFFFF8AA1)),
                  ),
                ],
                const SizedBox(height: 14),
                PremiumGradientButton(
                  onPressed: _isSaving ? null : _save,
                  child: Text(
                    _editing == null ? 'Ünvan Oluştur' : 'Ünvanı Güncelle',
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

enum _ServerSettingsAction { roles, invites, members, report }

Future<void> showServerSettingsSheet({
  required BuildContext context,
  required ServerRecord server,
  required String currentUid,
  required List<ServerMemberRecord> members,
  required List<ServerRoleRecord> roles,
  required ServerPermissionSet permissions,
  required ServerDataSource repository,
  required VoidCallback onServerLeft,
  ReportDataSource? reportRepository,
}) async {
  final action = await showModalBottomSheet<_ServerSettingsAction>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xF711152D),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _ServerSettingsSheet(
      server: server,
      currentUid: currentUid,
      members: members,
      roles: roles,
      permissions: permissions,
      repository: repository,
      onServerLeft: onServerLeft,
    ),
  );
  if (action == null || !context.mounted) return;
  switch (action) {
    case _ServerSettingsAction.roles:
      await showRolesManagerSheet(
        context: context,
        server: server,
        actorUid: currentUid,
        roles: roles,
        repository: repository,
      );
    case _ServerSettingsAction.invites:
      await showInviteManagerSheet(
        context: context,
        server: server,
        currentUid: currentUid,
        canManageInvites: permissions.canManageInvites,
        repository: repository,
      );
    case _ServerSettingsAction.members:
      await showMembersSheet(
        context: context,
        server: server,
        members: members,
        roles: roles,
        permissions: permissions,
        repository: repository,
      );
    case _ServerSettingsAction.report:
      await showReportUserSheet(
        context: context,
        reporterUid: currentUid,
        subjectUid: server.ownerUid,
        subjectDisplayName: server.name,
        repository: reportRepository,
      );
  }
}

class _ServerSettingsSheet extends StatefulWidget {
  const _ServerSettingsSheet({
    required this.server,
    required this.currentUid,
    required this.members,
    required this.roles,
    required this.permissions,
    required this.repository,
    required this.onServerLeft,
  });

  final ServerRecord server;
  final String currentUid;
  final List<ServerMemberRecord> members;
  final List<ServerRoleRecord> roles;
  final ServerPermissionSet permissions;
  final ServerDataSource repository;
  final VoidCallback onServerLeft;

  @override
  State<_ServerSettingsSheet> createState() => _ServerSettingsSheetState();
}

class _ServerSettingsSheetState extends State<_ServerSettingsSheet> {
  late final TextEditingController _nameController;
  late String _iconKey;
  late String _colorKey;
  bool _isSaving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.server.name);
    _iconKey = widget.server.iconKey;
    _colorKey = widget.server.colorKey;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _saveMetadata() async {
    if (_isSaving) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      await widget.repository.updateServer(
        serverId: widget.server.id,
        name: _nameController.text.trim(),
        iconKey: _iconKey,
        colorKey: _colorKey,
        description: widget.server.description,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
    } on ServerOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _error = error.diagnosticMessage;
      });
    }
  }

  Future<void> _confirmLeave() async {
    final isOwner = widget.server.ownerUid == widget.currentUid;
    final nextOwner = isOwner
        ? resolveNextOwner(
            members: widget.members,
            roles: widget.roles,
            currentOwnerUid: widget.currentUid,
          )
        : null;
    final body = !isOwner
        ? '"${widget.server.name}" sunucusundan ayrılmak istiyor musunuz?'
        : (nextOwner != null
              ? 'Sunucu sahipliği otomatik olarak ${nextOwner.displayName} adlı üyeye devredilecek ve ayrılacaksınız.'
              : 'Sunucudaki son üye olduğunuz için "${widget.server.name}" sunucusu silinecek.');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: PremiumTheme.panel,
        title: const Text('Sunucudan Ayrıl'),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text(
              'Ayrıl',
              style: TextStyle(color: Color(0xFFFF718A)),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _isSaving = true);
    try {
      await widget.repository.leaveServer(
        server: widget.server,
        currentUid: widget.currentUid,
        members: widget.members,
        roles: widget.roles,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.onServerLeft();
    } on ServerOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _error = error.diagnosticMessage;
      });
    }
  }

  Future<void> _confirmDeleteServer() async {
    if (_isSaving) return;
    if (widget.server.ownerUid != widget.currentUid) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        key: const Key('server-delete-confirm-dialog'),
        backgroundColor: PremiumTheme.panel,
        title: const Text(
          'Sunucuyu Sil / Kapat',
          style: TextStyle(color: Color(0xFFF4F5FF)),
        ),
        content: Text(
          '"${widget.server.name}" sunucusu, tüm kanalları, mesajları ve davetleri kalıcı olarak silinecek. Bu işlem geri alınamaz.',
          style: const TextStyle(color: PremiumTheme.mutedText),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            key: const Key('server-delete-confirm-button'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFE11D48),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Kalıcı Olarak Sil'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      await widget.repository.deleteServer(
        server: widget.server,
        ownerUid: widget.currentUid,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.onServerLeft();
    } on ServerOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _error = error.diagnosticMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _error = 'Sunucu silinemedi. Lütfen tekrar deneyin.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final isOwner = widget.server.ownerUid == widget.currentUid;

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
                _sheetHandle(),
                Row(
                  children: [
                    ServerIconBadge(
                      iconKey: _iconKey,
                      colorKey: _colorKey,
                      size: 44,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        widget.server.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFFF4F5FF),
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                if (widget.permissions.canManageServer) ...[
                  const SizedBox(height: 14),
                  TextField(
                    controller: _nameController,
                    maxLength: ServerLimits.maxServerNameLength,
                    decoration: const InputDecoration(
                      labelText: 'Sunucu adı',
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final option in ServerIconCatalog.options)
                        _IconPickerChip(
                          option: option,
                          colorOption: ServerColorCatalog.resolve(_colorKey),
                          selected: _iconKey == option.key,
                          onTap: () => setState(() => _iconKey = option.key),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    children: [
                      for (final option in ServerColorCatalog.options)
                        _ColorSwatchButton(
                          option: option,
                          selected: _colorKey == option.key,
                          onTap: () => setState(() => _colorKey = option.key),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  PremiumGradientButton(
                    onPressed: _isSaving ? null : _saveMetadata,
                    child: const Text('Ayarları Kaydet'),
                  ),
                ],
                const SizedBox(height: 12),
                if (widget.permissions.canManageRoles)
                  ListTile(
                    leading: const Icon(
                      Icons.badge_outlined,
                      color: PremiumTheme.cyan,
                    ),
                    title: const Text('Özel Ünvanlar'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(
                      context,
                    ).pop(_ServerSettingsAction.roles),
                  ),
                ListTile(
                  leading: const Icon(
                    Icons.link_rounded,
                    color: PremiumTheme.cyan,
                  ),
                  title: const Text('Davet Linki'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(
                    context,
                  ).pop(_ServerSettingsAction.invites),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.people_outline_rounded,
                    color: PremiumTheme.cyan,
                  ),
                  title: Text('Üyeler (${widget.members.length})'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(
                    context,
                  ).pop(_ServerSettingsAction.members),
                ),
                if (!isOwner)
                  ListTile(
                    key: const Key('server-report-button'),
                    leading: const Icon(
                      Icons.flag_outlined,
                      color: Color(0xFFFF8AA1),
                    ),
                    title: const Text('Sunucuyu Rapor Et'),
                    onTap: () => Navigator.of(
                      context,
                    ).pop(_ServerSettingsAction.report),
                  ),
                ListTile(
                  key: const Key('server-leave-button'),
                  leading: const Icon(
                    Icons.logout_rounded,
                    color: Color(0xFFFF718A),
                  ),
                  title: const Text(
                    'Sunucudan Ayrıl',
                    style: TextStyle(color: Color(0xFFFF718A)),
                  ),
                  onTap: _isSaving ? null : () => unawaited(_confirmLeave()),
                ),
                if (isOwner) ...[
                  const SizedBox(height: 6),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0x24E11D48),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0x70FF4F7A)),
                    ),
                    // Transparent Material between the colored DecoratedBox
                    // and the ListTile: without it the tile's InkWell
                    // splash paints on the sheet Material underneath the
                    // DecoratedBox background (hidden splash + framework
                    // assertion in tests).
                    child: Material(
                      type: MaterialType.transparency,
                      child: ListTile(
                      key: const Key('server-delete-button'),
                      leading: const Icon(
                        Icons.delete_forever_rounded,
                        color: Color(0xFFFF4F7A),
                      ),
                      title: const Text(
                        'Sunucuyu Sil / Kapat',
                        style: TextStyle(
                          color: Color(0xFFFF718A),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: const Text(
                        'Sunucuyu ve tüm kanalları kalıcı olarak kapatır.',
                        style: TextStyle(
                          color: Color(0xCCFFB2C2),
                          fontSize: 12,
                        ),
                      ),
                      onTap: _isSaving
                          ? null
                          : () => unawaited(_confirmDeleteServer()),
                      ),
                    ),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: const TextStyle(color: Color(0xFFFF8AA1)),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _IconPickerChip extends StatelessWidget {
  const _IconPickerChip({
    required this.option,
    required this.colorOption,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final ServerIconOption option;
  final ServerColorOption colorOption;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: selected
            ? colorOption.primary.withValues(alpha: 0.22)
            : const Color(0x16FFFFFF),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: selected ? colorOption.primary : const Color(0x28FFFFFF),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            option.icon,
            size: 18,
            color: selected ? colorOption.primary : PremiumTheme.mutedText,
          ),
          const SizedBox(width: 6),
          Text(
            option.label,
            style: TextStyle(
              color: selected
                  ? const Color(0xFFF4F5FF)
                  : PremiumTheme.mutedText,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}

class _ColorSwatchButton extends StatelessWidget {
  const _ColorSwatchButton({
    required this.option,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final ServerColorOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    customBorder: const CircleBorder(),
    child: Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: option.primary,
        border: Border.all(
          color: selected ? Colors.white : Colors.transparent,
          width: 2.5,
        ),
      ),
      child: selected
          ? const Icon(
              Icons.check_rounded,
              size: 18,
              color: PremiumTheme.midnight,
            )
          : null,
    ),
  );
}
