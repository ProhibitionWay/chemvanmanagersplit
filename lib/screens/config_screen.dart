import '../services/preset_io.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import '../models.dart';

class ConfigScreen extends StatefulWidget {
  const ConfigScreen({super.key, required this.initialConfig});
  final List<ChemCfg> initialConfig;

  @override
  State<ConfigScreen> createState() => _ConfigScreenState();
}

class _ConfigScreenState extends State<ConfigScreen> {
  Map<String, Map<String, bool>>? _importedLiveMap;
  bool? _importedLiveEnabled;
  late List<ChemCfg> _cfg;
  String? _picker;

  @override
  void initState() {
    super.initState();
    _cfg = widget.initialConfig
        .map((e) => ChemCfg.fromJson(e.toJson()))
        .toList();
    for (final c in _cfg) {
      c.normalize();
    }
  }

  List<String> get _choices =>
      kAvailableChemicals.where((c) => !_cfg.any((x) => x.name == c)).toList();

  void _addChem() {
    final name = _picker;
    if (name == null) return;
    if (_cfg.any((c) => c.name == name)) return;
    setState(() {
      _cfg.add(
        ChemCfg(name: name, toteCount: name == 'FR' ? 4 : 1)..normalize(),
      );
      _picker = null;
    });
  }

  void _remove(String name) =>
      setState(() => _cfg.removeWhere((c) => c.name == name));

  void _setToteCount(ChemCfg c, int delta) {
    setState(() {
      c.toteCount = (c.toteCount + delta).clamp(0, (c.name == 'FR' ? 6 : 4));
      c.normalize();
    });
  }

  Widget _toteRow({
    required int index,
    required ToteCfg tote,
    required VoidCallback onChanged,
  }) {
    return LayoutBuilder(
      builder: (context, cons) {
        final isWide = cons.maxWidth > 560;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            SizedBox(
              width: isWide ? (cons.maxWidth - 8) / 2 : cons.maxWidth,
              child: TextFormField(
                initialValue: tote.label.isEmpty ? 'Tote $index' : tote.label,
                decoration: const InputDecoration(
                  labelText: 'Tote Label',
                  helperText: 'Optional',
                ),
                onChanged: (v) {
                  tote.label = v;
                  onChanged();
                },
              ),
            ),
            SizedBox(
              width: isWide ? (cons.maxWidth - 8) / 2 : cons.maxWidth,
              child: DropdownButtonFormField<String>(
                hint: const Text('Unassigned'),
                value: tote.pump.isEmpty ? null : tote.pump,
                items: kPumpNumbers
                    .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                    .toList(),
                decoration: const InputDecoration(
                  labelText: 'Assign Pump (1–8)',
                ),
                onChanged: (v) {
                  tote.pump = v ?? tote.pump;
                  onChanged();
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _chemCard(ChemCfg c) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  c.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => _remove(c.name),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Text('Totes:'),
                const SizedBox(width: 4),
                IconButton(
                  onPressed: () => _setToteCount(c, -1),
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                Text('${c.toteCount}'),
                IconButton(
                  onPressed: () => _setToteCount(c, 1),
                  icon: const Icon(Icons.add_circle_outline),
                ),
                const SizedBox(width: 8),
                Text('(0–${c.name == 'FR' ? 6 : 4})'),
              ],
            ),
            const SizedBox(height: 8),
            Column(
              children: List.generate(c.toteCount, (i) {
                final t = c.totes[i];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _toteRow(
                    index: i + 1,
                    tote: t,
                    onChanged: () => setState(() {}),
                  ),
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Configuration'),
        actions: [
          IconButton(
            tooltip: 'Import preset',
            icon: const Icon(Icons.file_open),
            onPressed: () async {
              final data = await PresetIO.importPreset(context);
              if (data != null) {
                setState(() {
                  _cfg = (data['chemicals'] as List? ?? const [])
                      .map(
                        (e) => ChemCfg.fromJson(
                          Map<String, dynamic>.from(e as Map),
                        ),
                      )
                      .toList();
                  for (final c in _cfg) {
                    c.normalize();
                  }
                  _importedLiveEnabled = false;
                  _importedLiveMap = {
                    for (final c in _cfg) c.name: <String, bool>{},
                  };
                  _picker = null;
                });
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Preset imported. Review and press Save to apply.',
                    ),
                  ),
                );
              }
            },
          ),
          IconButton(
            tooltip: 'Export preset',
            icon: const Icon(Icons.ios_share),
            onPressed: () async {
              final pr = await SharedPreferences.getInstance();
              final bool liveEnabled = pr.getBool(Prefs.liveEnabled) ?? false;
              final Map<String, Map<String, bool>> liveMap = {};
              for (final chem in _cfg) {
                final s = pr.getString(Prefs.liveMapKey(chem.name));
                final map = <String, bool>{};
                if (s != null && s.isNotEmpty) {
                  try {
                    final raw = Map<String, dynamic>.from(
                      jsonDecode(s) as Map<String, dynamic>,
                    );
                    raw.forEach((k, v) => map[k] = (v == true));
                  } catch (_) {}
                }
                liveMap[chem.name] = map;
              }
              await PresetIO.exportPreset(
                config: _cfg,
                liveEnabled: liveEnabled,
                liveMap: liveMap,
              );
            },
          ),
          TextButton.icon(
            onPressed: () async {
              try {
                await HapticFeedback.vibrate();
              } catch (_) {}
              // If a preset was imported this session, force live OFF and clear maps on save
              if (_importedLiveEnabled != null || _importedLiveMap != null) {
                final pr = await SharedPreferences.getInstance();
                await pr.setBool(Prefs.liveEnabled, false);
                for (final c in _cfg) {
                  await pr.setString(
                    Prefs.liveMapKey(c.name),
                    jsonEncode(<String, bool>{}),
                  );
                }
              }
              Navigator.of(context).pop(_cfg);
            },

            icon: const Icon(Icons.save, size: 18),
            label: const Text('Save'),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 260,
                    child: DropdownButtonFormField<String>(
                      hint: const Text('Unassigned'),
                      value: _picker,
                      items: _choices
                          .map(
                            (c) => DropdownMenuItem(value: c, child: Text(c)),
                          )
                          .toList(),
                      decoration: const InputDecoration(
                        labelText: 'Add Chemical',
                        helperText: 'Pick from list',
                      ),
                      onChanged: (v) => setState(() => _picker = v),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: (_picker == null) ? null : _addChem,
                    icon: const Icon(Icons.add),
                    label: const Text('Add'),
                  ),
                  Text('Configured: ${_cfg.length}'),
                ],
              ),
              const SizedBox(height: 12),
              if (_cfg.isEmpty)
                Text(
                  'No chemicals configured yet.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ..._cfg.map(_chemCard),
              const SizedBox(height: 24),
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.cancel_outlined),
                  label: const Text('Cancel'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
