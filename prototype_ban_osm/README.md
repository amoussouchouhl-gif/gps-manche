# Prototype de propagation BAN–OSM

Prototype Python standard-library, **indépendant de l'application Flutter**.

## Exécution des tests
```bash
cd prototype_ban_osm
python -m unittest discover -v
```

## Périmètre exact
Ce prototype propage un identifiant de voie BAN depuis des tronçons OSM
déjà associés à **au moins deux adresses distinctes**, avec un score de
confiance minimum. La propagation s'arrête aux nœuds de degré routier
différent de deux et les conflits entre voies ne sont pas attribués.

## Limites à traiter avant usage réel
- Le rattachement spatial BAN → tronçon OSM n'est **pas implémenté**.
- La proximité des adresses, le bon côté de la rue, la numérotation et
  la pertinence du score sont à établir par un autre module.
- Un nœud de degré deux peut aussi marquer un changement de nom ou
  de nature de route : le prototype ne le détecte pas encore.
- Un carrefour peut être complexe (rond-point, voies séparées, ponts,
  chemins privés) : le degré du graphe seul est insuffisant.
- Aucun jeu de données réel de la Manche n'a encore été testé.
- Aucun APK Android n'est produit par ce prototype.

Il s'agit d'une **preuve de concept**, non d'un moteur cartographique validé.

## Nouveau module de candidats géométriques
Le fichier `snap.py` recherche un tronçon proche d'un point BAN dans un **système projeté métrique** (par exemple Lambert-93), et refuse les cas où deux routes sont presque aussi proches. Les seuils de 30 m et 5 m sont provisoires. Ce module ne prouve pas la desserte de l'adresse et ne doit pas alimenter automatiquement la propagation sans validation supplémentaire. Les tests sont synthétiques, pas encore fondés sur des données réelles de la Manche.
