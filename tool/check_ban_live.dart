import 'package:http/http.dart' as http;
import '../lib/ban_live_feed.dart';

Future<void> main() async {
  final keys = banTiles(49.635, -1.630, 49.642, -1.617);
  final client = http.Client();
  try {
    final results = await Future.wait(keys.map((key) => fetchBanTile(client, key)));
    final addresses = results.expand((tile) => tile).toList();
    if (addresses.isEmpty || addresses.any((a) => !a.commune.startsWith('50'))) {
      throw StateError('Flux BAN : aucune adresse réelle de la Manche reçue');
    }
    print('Flux BAN réel : ${addresses.length} adresses de la Manche décodées.');
  } finally {
    client.close();
  }
}
