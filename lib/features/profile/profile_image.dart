import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/theme/premium_theme.dart';
import 'profile_repository.dart';

class ProfileImage extends StatefulWidget {
  const ProfileImage({
    required this.path,
    required this.size,
    this.cover = false,
    super.key,
  });

  final String? path;
  final double size;
  final bool cover;

  @override
  State<ProfileImage> createState() => _ProfileImageState();
}

class _ProfileImageState extends State<ProfileImage> {
  late Future<Uint8List?> _image;

  @override
  void initState() {
    super.initState();
    _image = _load();
  }

  @override
  void didUpdateWidget(covariant ProfileImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path || oldWidget.cover != widget.cover) {
      _image = _load();
    }
  }

  Future<Uint8List?> _load() {
    final path = widget.path;
    if (path == null || path.isEmpty) return Future.value(null);
    return ProfileRepository().loadImage(
      path,
      maxBytes: widget.cover ? 8 * 1024 * 1024 : 5 * 1024 * 1024,
    );
  }

  @override
  Widget build(BuildContext context) {
    final child = FutureBuilder<Uint8List?>(
      future: _image,
      builder: (context, snapshot) {
        if (snapshot.hasData && snapshot.data != null) {
          return Image.memory(
            snapshot.data!,
            fit: BoxFit.cover,
            width: widget.cover ? double.infinity : widget.size,
            height: widget.cover ? widget.size * .42 : widget.size,
            errorBuilder: (context, error, stackTrace) => _placeholder(),
          );
        }
        return _placeholder(
          loading:
              snapshot.connectionState == ConnectionState.waiting &&
              widget.path != null,
        );
      },
    );

    if (widget.cover) {
      return SizedBox(
        width: double.infinity,
        height: widget.size * .42,
        child: ClipRRect(borderRadius: BorderRadius.circular(22), child: child),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.size * .32),
      child: SizedBox(width: widget.size, height: widget.size, child: child),
    );
  }

  Widget _placeholder({bool loading = false}) => Container(
    width: widget.cover ? double.infinity : widget.size,
    height: widget.cover ? widget.size * .42 : widget.size,
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: [
          PremiumTheme.pink.withOpacity(.38),
          PremiumTheme.cyan.withOpacity(.30),
        ],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    ),
    child: Center(
      child: loading
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(
              widget.cover ? Icons.image_outlined : Icons.person_rounded,
              color: Colors.white.withOpacity(.86),
              size: widget.cover ? 34 : widget.size * .52,
            ),
    ),
  );
}
