# Correspondance BAN–OSM : propagation entre carrefours

## Objectif
Utiliser les noms de voies de la Base Adresse Nationale comme étiquettes prioritaires sur les routes OpenStreetMap, sans modifier directement OSM.

## Règle métier
Regrouper les adresses par identifiant de voie BAN et commune. Lorsqu'au moins deux adresses proches de la même voie permettent une correspondance fiable avec le réseau routier, attribuer le nom BAN aux tronçons correspondants et prolonger l'étiquette jusqu'au premier carrefour en amont et au premier carrefour en aval.

## Sécurité de correspondance
- La proximité de deux adresses est un indice, pas une preuve : vérifier accessibilité, voies parallèles, cohérence de la numérotation et continuité du graphe.
- Un carrefour est une intersection routière réelle, pas un simple nœud géométrique OSM.
- Ne pas franchir un embranchement ambigu ou un changement avéré de voie.
- En cas de doute, conserver provisoirement le nom OSM et signaler le cas pour validation.
- Conserver pour chaque attribution la provenance, les tronçons, la version des données et un indicateur de confiance.

## Validation
Tester notamment carrefours en T, ronds-points, impasses, chemins privés, routes parallèles, voies sans numéro et limites communales.

## État
Spécification documentée. Algorithme non implémenté ni testé sur données réelles.
