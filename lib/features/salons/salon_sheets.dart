import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/premium_theme.dart';
import 'salon_model.dart';
import 'salon_repository.dart';

Future<SalonRecord?> showCreateSalonSheet({
  required BuildContext context,
  required String serverId,
  required String ownerUid,
  required SalonDataSource repository,
}) => showModalBottomSheet<SalonRecord>(
  context: context,
  isScrollControlled: true,
  backgroundColor: const Color(0xF711152D),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: (_) => _CreateSalonSheet(
    serverId: serverId,
    ownerUid: ownerUid,
    repository: repository,
  ),
);

class _CreateSalonSheet extends StatefulWidget {
  const _CreateSalonSheet({
    required this.serverId,
    required this.ownerUid,
    required this.repository,
  });

  final String serverId;
  final String ownerUid;
  final SalonDataSource repository;

  @override
  State<_CreateSalonSheet> createState() => _CreateSalonSheetState();
}

class _CreateSalonSheetState extends State<_CreateSalonSheet> {
  final TextEditingController _nameController = TextEditingController(
    text: 'Sinema Salonu',
  );
  bool _isSaving = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    final cleanName = _nameController.text.trim();
    if (cleanName.length < SalonLimits.minNameLength ||
        cleanName.length > SalonLimits.maxNameLength) {
      setState(() => _error = 'Salon adı 2 ile 40 karakter arasında olmalıdır.');
      return;
    }
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      final created = await widget.repository.createSalon(
        serverId: widget.serverId,
        ownerUid: widget.ownerUid,
        name: cleanName,
        venueType: SalonVenueType.cinema,
      );
      if (!mounted) return;
      Navigator.of(context).pop(created);
    } on SalonOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _error = error.diagnosticMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _error = 'Salon oluşturulamadı.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    const venue = SalonVenueType.cinema;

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
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: const Color(0x40FFFFFF),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const Text(
                  '3D Salon Oluştur',
                  style: TextStyle(
                    color: Color(0xFFF4F5FF),
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Aynı anda en fazla 5 üye salonda buluşabilir.',
                  style: TextStyle(color: PremiumTheme.mutedText, fontSize: 12.5),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: const Color(0xD91A1F3C),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: PremiumTheme.cyan.withValues(alpha: 0.55),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          gradient: PremiumTheme.accentGradient,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          venue.icon,
                          color: PremiumTheme.midnight,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              venue.label,
                              style: const TextStyle(
                                color: Color(0xFFF4F5FF),
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              venue.description,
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
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const Key('create-salon-name-input'),
                  controller: _nameController,
                  enabled: !_isSaving,
                  maxLength: SalonLimits.maxNameLength,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Salon adı',
                    hintText: 'Örn: Gece Sineması',
                    counterText: '',
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    style: const TextStyle(
                      color: Color(0xFFFF8AA1),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                PremiumGradientButton(
                  onPressed: _isSaving ? null : () => unawaited(_submit()),
                  child: _isSaving
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: PremiumTheme.midnight,
                          ),
                        )
                      : const Text('3D Sinema Salonunu Oluştur'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<SalonCharacterOption?> showSalonCharacterPickerSheet({
  required BuildContext context,
  required SalonRecord salon,
  String initialKey = SalonCharacterCatalog.defaultKey,
}) => showModalBottomSheet<SalonCharacterOption>(
  context: context,
  isScrollControlled: true,
  backgroundColor: const Color(0xF711152D),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: (_) => _CharacterPickerSheet(
    salon: salon,
    initialKey: initialKey,
  ),
);

class _CharacterPickerSheet extends StatefulWidget {
  const _CharacterPickerSheet({
    required this.salon,
    required this.initialKey,
  });

  final SalonRecord salon;
  final String initialKey;

  @override
  State<_CharacterPickerSheet> createState() => _CharacterPickerSheetState();
}

class _CharacterPickerSheetState extends State<_CharacterPickerSheet> {
  late String _selectedKey;

  @override
  void initState() {
    super.initState();
    _selectedKey = SalonCharacterCatalog.resolve(widget.initialKey).key;
  }

  @override
  Widget build(BuildContext context) {
    final selectedOption = SalonCharacterCatalog.resolve(_selectedKey);
    return Theme(
      data: PremiumTheme.darkTheme,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: const Color(0x40FFFFFF),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Text(
                  widget.salon.name,
                  style: const TextStyle(
                    color: Color(0xFFF4F5FF),
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'İnsan karakterini seç • ${widget.salon.occupancy}/${SalonLimits.maxOccupancy} kişi içeride',
                  style: const TextStyle(
                    color: PremiumTheme.mutedText,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 14),
              for (final option in SalonCharacterCatalog.options) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: EnanoPressable(
                    child: Material(
                      color: option.key == _selectedKey
                          ? const Color(0xFF1A2447)
                          : const Color(0xB8151A34),
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        key: Key('salon-char-${option.key}'),
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => setState(() => _selectedKey = option.key),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: option.key == _selectedKey
                                  ? option.accentColor
                                  : const Color(0x28FFFFFF),
                              width: option.key == _selectedKey ? 1.5 : 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: option.accentColor.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: option.accentColor.withValues(alpha: 0.65),
                                  ),
                                ),
                                child: Icon(
                                  option.icon,
                                  color: option.accentColor,
                                  size: 22,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      option.label,
                                      style: const TextStyle(
                                        color: Color(0xFFF4F5FF),
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      option.subtitle,
                                      style: const TextStyle(
                                        color: PremiumTheme.mutedText,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (option.key == _selectedKey)
                                Icon(
                                  Icons.check_circle_rounded,
                                  color: option.accentColor,
                                  size: 22,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              PremiumGradientButton(
                onPressed: () => Navigator.of(context).pop(selectedOption),
                child: const Text('Salona Gir'),
              ),
            ],
            ),
          ),
        ),
      ),
    );
  }
}
