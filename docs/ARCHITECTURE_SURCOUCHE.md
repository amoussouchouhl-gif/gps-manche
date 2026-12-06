# GPS Manche — principe impératif de surcouche

GPS Manche utilise OpenStreetMap comme fond cartographique et graphe routier **en lecture seule**. Aucune correction BAN ne doit modifier, écraser, publier ou envoyer une édition aux données OpenStreetMap.

## Sources séparées
- **OSM** : géométrie des voies, carrefours, routage et fond de carte. Les identifiants et noms OSM originaux restent inchangés.
- **BAN** : noms officiels de voies, adresses, communes et identifiants, conservés séparément avec leur provenance.
- **Surcouche GPS Manche** : table indépendante de correspondances vérifiées `(segment_osm_id, ban_voie_id, commune_id, nom_affiche, confiance, provenance, date)`. Elle ne remplace jamais les enregistrements OSM.

## Règles d'affichage
1. Sans correspondance BAN indépendamment vérifiée, afficher le nom OSM d'origine (ou aucun nom si absent).
2. Une simple proximité ou égalité de libellés BAN/OSM produit au mieux une **candidate**, jamais une correction automatiquement approuvée.
3. N'utiliser le nom BAN en surcouche qu'après vérification indépendante, confiance >= 0,85, et au moins deux adresses BAN distinctes sur le même tronçon continu entre intersections.
4. Ne pas propager un nom au-delà du premier carrefour, ni sur une branche ambiguë. Conserver les conflits pour revue manuelle.
5. Préserver l'attribution et les licences de chaque source; ne jamais présenter la surcouche comme une modification OSM.

## Contrat technique
Les scripts d'audit sont **en lecture seule**. Les futures interfaces de rendu recevront deux couches distinctes (OSM et corrections BAN approuvées) et choisiront le libellé à afficher à l'exécution. Aucune écriture dans le fichier PBF OSM, aucune requête de modification vers l'API OSM, aucune publication d'un fichier OSM altéré.

## Vérification
Un test doit contrôler qu'une candidate non approuvée ne remplace pas le libellé OSM, et qu'une correction approuvée n'affecte que le libellé rendu, jamais la donnée source.
