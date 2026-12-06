# GPS Manche — cahier des charges initial

## Objectif
Prototype Android gratuit à tester sur un téléphone personnel, destiné à la navigation automobile dans le département de la Manche (50). Pas de publicité ni d'abonnement.

## Version 1
- Carte basée sur OpenStreetMap (respect des licences et des politiques de tuiles).
- Recherche d'adresses françaises par le service officiel de géocodage donnant accès aux données de la Base Adresse Nationale, avec filtrage géographique sur la Manche et validation des résultats.
- Géolocalisation GPS avec permission explicite.
- Calcul d'itinéraires automobiles avec moteur routier à sélectionner (Valhalla ou GraphHopper).
- Affichage de l'itinéraire et bouton de démarrage de navigation; guidage vocal et recalcul automatique prévus pour une étape suivante.
- Connexion Internet requise pour la première version; architecture permettant une évolution hors ligne.

## Technique
Flutter / Android; dépôt privé GitHub; compilation APK envisagée via GitHub Actions. Vérifier les versions Flutter, Android SDK et les licences et limites des services avant intégration.

## Étapes
1. Créer le squelette Flutter et l'écran de carte.
2. Brancher la recherche officielle d'adresses et tester les lieux-dits.
3. Ajouter position GPS et calcul d'itinéraire.
4. Mettre en place CI Android et produire un APK de test.
5. Tester sur le téléphone, corriger, puis envisager guidage vocal et hors ligne.

## État
Document de cadrage seulement : aucun APK compilé et aucune connexion API intégrée à ce stade.
