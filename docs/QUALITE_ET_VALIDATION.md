# GPS Manche — exigences de qualité et validation

## Principes
- Architecture Flutter modulaire : présentation, domaine, accès aux données (géocodage, carte, routage, localisation).
- Dépendances et versions explicitement fixées, sans secrets dans le dépôt.
- Gestion explicite des états de chargement, erreurs réseau, absence de permission et absence de résultats.
- Respect des licences et conditions d'utilisation des services de cartes et géocodage.
- Confidentialité par défaut : localisation utilisée seulement pour la navigation, permissions minimales, pas de télémétrie personnelle sans nécessité et consentement approprié.

## Critères d'acceptation de la V1
1. Une adresse BAN du département 50 peut être recherchée, sélectionnée et affichée avec ses coordonnées; les résultats hors zone sont traités explicitement.
2. Une erreur réseau ou une adresse introuvable ne bloque pas l'interface.
3. Le refus de permission de localisation est géré sans plantage.
4. Un itinéraire automobile valide est affiché avec distance et durée estimées, sans inventer d'itinéraire si le moteur échoue.
5. Analyse statique et tests automatisés passent avant la construction de l'APK.
6. L'APK de test est identifié par une version et une révision du code.

## Stratégie de tests
- Tests unitaires : validation des coordonnées, filtrage Manche, décodage des réponses BAN, gestion des erreurs.
- Tests de widgets : recherche, chargement, absence de résultat, permission refusée.
- Tests d'intégration : service officiel de géocodage et moteur de routage, avec tests isolés des dépendances externes.
- Tests terrain sur Android : localisation, précision des adresses rurales, itinéraires, perte de réseau, consommation de batterie.

## Processus de livraison
- Revue de chaque changement et commits descriptifs.
- `dart format`, `flutter analyze`, `flutter test` dans la CI avant la compilation Android.
- Compilation reproductible dans GitHub Actions avec versions d'outils contrôlées.
- Aucun APK annoncé comme prêt avant un workflow terminé avec succès et un artefact récupérable.

## État
Plan de qualité documenté. Les contrôles et le code restent à implémenter et à exécuter.
