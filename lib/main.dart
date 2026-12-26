import 'package:flutter/material.dart';

import 'app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache
    ..maximumSize = 100
    ..maximumSizeBytes = 32 << 20;
  runApp(const MobileApp());
}
