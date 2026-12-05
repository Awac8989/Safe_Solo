/// Thư viện 8 bản nhạc chuông Jazz Piano & Cổ điển (Classical Piano) tích hợp sẵn trong ứng dụng
/// (`android/app/src/main/res/raw/ringtone_*.m4a`), 100% không bản quyền / giấy phép mở
/// (Public Domain, CC0 1.0, CC BY 3.0 từ Wikimedia Commons).
enum BuiltInRingtoneGenre {
  jazzPiano,
  classical,
}

class BuiltInRingtone {
  const BuiltInRingtone({
    required this.id,
    required this.resName,
    required this.title,
    required this.composer,
    required this.mood,
    required this.genre,
    required this.licenseLabel,
    this.durationLabel = '0:26',
  });

  final String id;
  final String resName;
  final String title;
  final String composer;
  final String mood;
  final BuiltInRingtoneGenre genre;
  final String licenseLabel;
  final String durationLabel;

  /// URI nội bộ được `EmergencyAlarmHelper.resolveBuiltinRawUri()` giải mã trực tiếp từ `res/raw/`.
  String get uri => 'builtin://$resName';

  String get displayTitle => '$title · $composer';
}

const List<BuiltInRingtone> kBuiltInRingtones = [
  // ── 4 bản Jazz Piano ──────────────────────────────────────────────────────
  BuiltInRingtone(
    id: 'jazz_brunch',
    resName: 'ringtone_jazz_brunch',
    title: 'Jazz Brunch',
    composer: 'Kevin MacLeod',
    mood: 'Jazz piano sáng ấm áp, êm dịu như quán cà phê',
    genre: BuiltInRingtoneGenre.jazzPiano,
    licenseLabel: 'CC BY 3.0',
  ),
  BuiltInRingtone(
    id: 'jazz_lounge',
    resName: 'ringtone_jazz_lounge',
    title: 'Backbay Lounge',
    composer: 'Kevin MacLeod',
    mood: 'Lounge piano nhẹ nhàng, thư thái & sang trọng',
    genre: BuiltInRingtoneGenre.jazzPiano,
    licenseLabel: 'CC BY 3.0',
  ),
  BuiltInRingtone(
    id: 'jazz_bossa',
    resName: 'ringtone_jazz_bossa',
    title: 'Casa Bossa Nova',
    composer: 'Kevin MacLeod',
    mood: 'Piano Bossa Nova tươi vui, nhịp điệu thoải mái',
    genre: BuiltInRingtoneGenre.jazzPiano,
    licenseLabel: 'CC BY 3.0',
  ),
  BuiltInRingtone(
    id: 'jazz_heliotrope',
    resName: 'ringtone_jazz_heliotrope',
    title: 'Heliotrope Bouquet',
    composer: 'Scott Joplin',
    mood: 'Độc tấu piano ragtime-jazz mộc mạc, trong trẻo',
    genre: BuiltInRingtoneGenre.jazzPiano,
    licenseLabel: 'Public Domain',
  ),

  // ── 4 bản Cổ điển Piano (100% CC0 / Public Domain) ────────────────────────
  BuiltInRingtone(
    id: 'classic_clair_de_lune',
    resName: 'ringtone_classic_clair_de_lune',
    title: 'Clair de Lune (Ánh Trăng)',
    composer: 'Claude Debussy',
    mood: 'Giai điệu piano ánh trăng lãng mạn, bình yên',
    genre: BuiltInRingtoneGenre.classical,
    licenseLabel: 'Public Domain',
  ),
  BuiltInRingtone(
    id: 'classic_nocturne',
    resName: 'ringtone_classic_nocturne',
    title: 'Nocturne Op. 9 No. 2',
    composer: 'Frédéric Chopin',
    mood: 'Dạ khúc piano kinh điển, sâu lắng & tinh tế',
    genre: BuiltInRingtoneGenre.classical,
    licenseLabel: 'CC0',
  ),
  BuiltInRingtone(
    id: 'classic_gymnopedie',
    resName: 'ringtone_classic_gymnopedie',
    title: 'Gymnopédie No. 1',
    composer: 'Erik Satie',
    mood: 'Tiếng đàn piano chậm rãi, xoa dịu căng thẳng',
    genre: BuiltInRingtoneGenre.classical,
    licenseLabel: 'CC0',
  ),
  BuiltInRingtone(
    id: 'classic_fur_elise',
    resName: 'ringtone_classic_fur_elise',
    title: 'Für Elise',
    composer: 'Ludwig van Beethoven',
    mood: 'Bản tình ca piano cổ điển quen thuộc, dễ nhận biết',
    genre: BuiltInRingtoneGenre.classical,
    licenseLabel: 'Public Domain',
  ),
];

List<BuiltInRingtone> builtInRingtonesByGenre(BuiltInRingtoneGenre genre) =>
    kBuiltInRingtones.where((r) => r.genre == genre).toList(growable: false);

BuiltInRingtone? findBuiltInRingtoneByUri(String? rawUri) {
  final clean = (rawUri ?? '').trim().toLowerCase();
  if (!clean.startsWith('builtin://')) return null;
  for (final r in kBuiltInRingtones) {
    if (r.uri.toLowerCase() == clean || 'builtin://${r.id}' == clean) {
      return r;
    }
  }
  return null;
}
