# Surcouche Android — BAN Manche

Version 0.1.4 : le fond raster OSM et le routage existant sont inchangés. Le bouton BAN active/désactive des repères indépendants. Le zoom 15,5 minimum et la limitation des étiquettes réduisent la densité. Les mentions BAN ne constituent pas des associations à une route OSM.

## Données
La compilation télécharge le fichier départemental officiel BAN (50) avec Licence Ouverte 2.0. Le générateur Python sélectionne au moins deux identifiants d'adresses distincts par groupe voie/commune/cellule et positionne un repère sur une coordonnée d'adresse effectivement fournie par la BAN. La date de téléchargement et la provenance sont intégrées à l'APK. L'affichage des repères ne requiert pas d'appel réseau BAN après installation. Le fond OSM nécessite toujours son propre accès réseau.

Pour compiler localement, exécuter `python3 prototype_ban_osm/build_ban_overlay.py` avant `flutter pub get`.

## Tronçons vérifiés
Le fichier assets/ban_osm_approved.json est volontairement vide : aucune association réelle n'a encore été approuvée. Une association vérifiée est représentée par un segment vert et une étiquette BAN ✓. Elle doit respecter toutes les règles de docs/ARCHITECTURE_SURCOUCHE.md (notamment continuité, absence de propagation à travers une intersection, commune et preuves indépendantes).

Chaque enregistrement contient status=approved, confidence de 0,85 à 1, segment_osm_id, ban_voie_id, commune_id, nom_affiche, provenance, date ISO, evidence (objets address_id et verification distincts) et geometry (suite de coordonnées [latitude,longitude]). Le lecteur écarte les doublons d'identifiant de tronçon, les données hors Manche, les géométries invalides et les preuves insuffisantes. Cette vérification de structure ne remplace pas la validation terrain/topologique en amont.

Les noms intégrés aux tuiles raster OSM ne peuvent être retirés sélectivement : un futur rendu vectoriel pourra gérer la visibilité des libellés par tronçon sans modifier les données OSM. Aucun changement n'est envoyé à OSM.
