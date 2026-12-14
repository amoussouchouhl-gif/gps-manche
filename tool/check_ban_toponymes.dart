import 'package:vector_tile/raw/proto/vector_tile.pb.dart' as mvt;
import '../lib/ban_live_feed.dart';

mvt.VectorTile_Value text(String s) => mvt.VectorTile_Value()..stringValue = s;

// Vector-tile protobuf Value field 5 is uint64 (wire type varint).
mvt.VectorTile_Value count(int n) => mvt.VectorTile_Value.fromBuffer([0x28, n]);

mvt.VectorTile_Layer layer(String name) => mvt.VectorTile_Layer()
  ..name = name
  ..version = 2
  ..extent = 4096
  ..keys.addAll(['id', 'nomVoie', 'codeCommune', 'nomCommune', 'nbNumeros', 'type']);

void add(mvt.VectorTile_Layer l, String id, String name, String commune,
    {int? numbers, String? type, bool town = false}) {
  final f = mvt.VectorTile_Feature()
    ..type = mvt.VectorTile_GeomType.POINT
    ..geometry.addAll([9, 4096, 4096]);
  void put(int k, mvt.VectorTile_Value v) {
    final i = l.values.length;
    l.values.add(v);
    f.tags.addAll([k, i]);
  }
  put(0, text(id));
  put(1, text(name));
  put(2, text(commune));
  if (town) put(3, text('Saint-Lô'));
  if (numbers != null) put(4, count(numbers));
  if (type != null) put(5, text(type));
  l.features.add(f);
}

void main() {
  final coords = banTiles(49.1, -1.1, 49.1, -1.1).single.split('/').map(int.parse).toList();
  final top = layer('toponymes');
  add(top, 'a', 'Voie sans numéro', '50502', numbers: 0);
  add(top, 'b', 'Voie numérotée', '50502', numbers: 5);
  add(top, 'c', 'Hors Manche', '14118', numbers: 0);
  add(top, 'd', 'Lieu-dit', '50502', numbers: 3, type: 'lieu-dit');
  add(top, 'e', 'Nombre inconnu', '50502');
  final adr = layer('adresses');
  add(adr, 'f', 'Voie numérotée', '50502', town: true);
  final tile = mvt.VectorTile()..layers.addAll([top, adr]);
  final out = decodeBanTile(tile.writeToBuffer(), coords[0], coords[1]);
  final names = out.where((a) => a.isToponym).map((a) => a.id).toSet();
  if (names.length != 3 || !names.containsAll(['a', 'd', 'e']) ||
      out.where((a) => !a.isToponym).single.id != 'f') {
    throw StateError('Unexpected BAN toponym/address result: ${out.map((a) => a.id).toList()}');
  }
  print('BAN: voie sans numero, lieu-dit, filtre Manche et donnees adresse valides');
}
