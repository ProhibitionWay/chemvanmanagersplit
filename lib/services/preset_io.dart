
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models.dart'; // assuming ChemCfg etc are defined there

class PresetIO {
  /// Export current configuration + live state as JSON, share via system dialog.
  static Future<void> exportPreset({
    required List<ChemCfg> config,
    required bool liveEnabled,
    required Map<String, Map<String, bool>> liveMap,
  }) async {
    final data = {
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'app': 'Chemvan Calculator',
      'chemicals': config.map((c) => c.toJson()).toList(),
      'liveEnabled': liveEnabled,
      'liveMap': liveMap,
    };

    final jsonStr = const JsonEncoder.withIndent('  ').convert(data);

    final dir = await getTemporaryDirectory();
    final filename = 'chemvan_preset_${DateTime.now().millisecondsSinceEpoch}.chemvan.json';
    final file = File('${dir.path}/$filename');
    await file.writeAsString(jsonStr);

    await Share.shareXFiles([XFile(file.path)], text: 'Chemvan configuration preset');
  }

  /// Import a preset file and return parsed payload.
  static Future<Map<String, dynamic>?> importPreset(BuildContext context) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json', 'chemvan.json'],
    );
    if (result == null || result.files.single.path == null) return null;

    final file = File(result.files.single.path!);
    try {
      final raw = await file.readAsString();
      final data = json.decode(raw);
      if (data is! Map<String, dynamic>) throw Exception('Invalid schema');
      if (data['version'] != 1) throw Exception('Unsupported preset version');
      return data;
    } catch (e) {
      // ignore: use_build_context_synchronously
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Invalid preset'),
          content: Text('Could not import preset: $e'),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('OK'))
          ],
        ),
      );
      return null;
    }
  }
}
