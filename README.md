# vise-youtube

Mod **VISE** (VI Script Extender) pour GTA VI (build 1.0.2.1) : affiche **YouTube sur le téléphone du personnage**.

## Fonctionnalités

- Ajoute une app **YouTube** sur l'écran d'accueil du téléphone en jeu (via le pont `vise.gameui.phone`).
- Quand le téléphone est ouvert, l'interface YouTube (barre rouge, liste de vidéos, vignettes, titres, chaînes, vues) est dessinée **à l'intérieur de l'écran du téléphone** grâce à `vise.gameui.phone.screen_rect()`.
- Lancer l'app ouvre une page native avec la liste des vidéos ; un clic lance la « lecture » (barre de progression sur l'écran du téléphone).
- Touche **F9** pour forcer l'affichage à l'écran même sans ouvrir le téléphone.
- Entrée dans le menu VISE (**Extensions & Custom Menus**) avec un panneau de contrôle.
- Hot-reload : modifier le fichier `.luau` en jeu recharge le script automatiquement.

## Installation

1. Installe VISE (voir [letilav0/VISE](https://github.com/letilav0/VISE#install-30-seconds)).
2. Copie `youtube_phone.luau` dans le dossier **`scripts/`** de VISE (à côté de l'exécutable de ton runner).
3. (Optionnel) place des vignettes `thumb1.png`, `thumb2.png`, … dans `scripts/youtube_assets/`.

## Utilisation

- Ouvre le téléphone du personnage et lance l'app **YouTube**, ou
- appuie sur **F9** pour forcer l'affichage.

## Fichiers

| Fichier | Rôle |
| :--- | :--- |
| `youtube_phone.luau` | Le mod, à déposer dans `scripts/` |
