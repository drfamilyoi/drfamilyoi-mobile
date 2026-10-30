import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: implementation_imports
import 'package:flutter_test/src/_binding_io.dart' as test_assets;
import 'package:google_fonts/google_fonts.dart';
// ignore: implementation_imports
import 'package:google_fonts/src/google_fonts_base.dart' as fonts;

const _variants = {
  'Regular': 'regular',
  'Medium': '500',
  'SemiBold': '600',
  'Bold': '700',
};

class _FixtureManifest implements AssetManifest {
  @override
  List<String> listAssets() => _variants.keys
      .map((name) => 'test/fonts/SourceSerif4-$name.ttf')
      .toList();

  @override
  List<AssetMetadata>? getAssetVariants(String key) => null;
}

/// Loads tracked fonts before layout, without runtime downloads or device caches.
/// Register with setUpAll, before any test creates a Google Fonts style.
/// Call before installing a custom flutter/assets mock. The temporary mock is
/// removed after preloading, restoring Flutter's standard test asset handler.
Future<void> loadRenderFonts() async {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final data = <String, ByteData>{};
  for (final entry in _variants.entries) {
    final bytes = ByteData.sublistView(
      await File('test/fonts/SourceSerif4-${entry.key}.ttf').readAsBytes(),
    );
    data['test/fonts/SourceSerif4-${entry.key}.ttf'] = bytes;
    await (FontLoader(
      'SourceSerif4_${entry.value}',
    )..addFont(Future.value(bytes))).load();
  }

  final oldManifest = fonts.assetManifest;
  final oldFetching = GoogleFonts.config.allowRuntimeFetching;
  GoogleFonts.config.allowRuntimeFetching = false;
  fonts.assetManifest = _FixtureManifest();
  final messenger = binding.defaultBinaryMessenger;
  messenger.setMockMessageHandler('flutter/assets', (message) async {
    final path = const StringCodec().decodeMessage(message);
    return data[path];
  });
  try {
    for (final weight in [
      FontWeight.w400,
      FontWeight.w500,
      FontWeight.w600,
      FontWeight.w700,
    ]) {
      GoogleFonts.sourceSerif4(fontWeight: weight);
    }
    await GoogleFonts.pendingFonts();
  } finally {
    messenger.setMockMessageHandler('flutter/assets', null);
    test_assets.mockFlutterAssets();
    fonts.assetManifest = oldManifest;
    GoogleFonts.config.allowRuntimeFetching = oldFetching;
  }
  // Engine and Google Fonts keep successfully loaded families for this test
  // process. Do not clear their registry: subsequent tests reuse those fonts.
}
