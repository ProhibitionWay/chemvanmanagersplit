// ---------------- Pref Keys ----------------
class Prefs {
  static const darkMode = 'chemvan.darkMode';
  static const configJson = 'chemvan.config.json.v3';
  static const ppuAdvisorJson = 'chemvan.ppu_advisor.v1';

  static String inputsKey(String chem) => 'chemvan.inputs.$chem';
  static String outputsKey(String chem) => 'chemvan.outputs.$chem';

  static String liveEnabled = 'chemvan.live.enabled';
  static String liveMapKey(String chem) => 'chemvan.live.map.$chem';

  // Logs
  static const logsJson = 'chemvan.logs.v1';
}

// ---------------- Config Model ----------------
const List<String> kAvailableChemicals = <String>[
  'Biocide',
  'Scale',
  'FR',
  'Surfactant',
];

// Pumps are numbered 1–8
const List<String> kPumpNumbers = <String>[
  '1',
  '2',
  '3',
  '4',
  '5',
  '6',
  '7',
  '8',
];

class ToteCfg {
  String pump; // "1".."8"
  String label;
  ToteCfg({this.pump = '', this.label = ''});
  Map<String, dynamic> toJson() => {'pump': pump, 'label': label};
  factory ToteCfg.fromJson(Map<String, dynamic> j) => ToteCfg(
    pump: j['pump'] as String? ?? '',
    label: j['label'] as String? ?? '',
  );
}

class ChemCfg {
  String name;
  int toteCount; // 1..8
  List<ToteCfg> totes;
  ChemCfg({required this.name, this.toteCount = 0, List<ToteCfg>? totes})
    : totes = totes ?? <ToteCfg>[];

  Map<String, dynamic> toJson() => {
    'name': name,
    'toteCount': toteCount,
    'totes': totes.map((t) => t.toJson()).toList(),
  };

  factory ChemCfg.fromJson(Map<String, dynamic> j) => ChemCfg(
    name: j['name'] as String? ?? 'Unnamed',
    toteCount: (j['toteCount'] as num?)?.toInt() ?? 0,
    totes: (j['totes'] as List<dynamic>? ?? [])
        .map((e) => ToteCfg.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(),
  );

  void normalize() {
    // Universal tote limit (no chemical-specific max)
    toteCount = toteCount.clamp(1, 8);

    if (totes.length < toteCount) {
      totes.addAll(
        List<ToteCfg>.generate(toteCount - totes.length, (_) => ToteCfg()),
      );
    } else if (totes.length > toteCount) {
      totes.removeRange(toteCount, totes.length);
    }
  }
}

// ---------------- Log Model ----------------
class LogEntry {
  final String id; // unique
  String timestamp; // ISO-8601 string
  String body; // human-readable text body

  LogEntry({required this.id, required this.timestamp, required this.body});

  Map<String, dynamic> toJson() => {
    'id': id,
    'timestamp': timestamp,
    'body': body,
  };
  factory LogEntry.fromJson(Map<String, dynamic> j) => LogEntry(
    id: j['id'] as String,
    timestamp: j['timestamp'] as String? ?? '',
    body: j['body'] as String? ?? '',
  );
}
