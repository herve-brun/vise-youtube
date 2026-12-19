# vise-youtube

YouTube sur le téléphone iFruit de GTA VI, sous forme d’un **mod VISE autonome basé sur [phone-kit](https://github.com/dazacode/phone-kit)**.

Le mod ajoute une tuile YouTube, affiche le site dans un WebView2 hors écran, capture les images et les dessine dans le render target du téléphone tenu par le personnage. Il ne modifie ni ne recompile `vodka.exe` et ne demande aucun patch du code source de VODKA.

> **Statut : première version en cours de validation.** Les contrôles statiques sont automatisés, mais la compilation Windows et le fonctionnement dans GTA/VODKA doivent être vérifiés sur la machine cible. La compatibilité avec une version de LARP ne garantit pas celle de VODKA.

## Prérequis

- Windows 10 ou 11 x64.
- Microsoft Edge WebView2 Runtime.
- GTA VI PC build `1.0.2.1`.
- VODKA avec le bundle complet VISE `0.5.2` ou plus récent, incluant `scripts/lib/ui_kit_draw.luau`.
- Une connexion Internet pour charger YouTube et ses vidéos.

## Installer depuis l’archive

1. Téléchargez le ZIP produit par la CI ou compilez-le vous-même.
2. Fermez VODKA et GTA VI.
3. Extrayez **tout** le ZIP, puis double-cliquez sur `Install.cmd`.
4. Si plusieurs installations sont détectées, précisez le dossier contenant `vodka.exe` :

```powershell
.\install.ps1 -RunnerPath "D:\Games\VODKA"
```

L’installation directe attend la disposition VISE documentée : `vise.ini`, `plugins/` et `scripts/` à côté de `vodka.exe`. Elle copie uniquement les fichiers de `herve-brun.vise-youtube` ; elle ne touche pas aux autres mods.

Pour une installation gérée par Keystone, utilisez plutôt :

```powershell
.\install.ps1 -ModsPath "D:\Games\VODKA\mods"
```

Dans ce mode, lancez ensuite vos commandes Keystone habituelles. L’installateur ne lance jamais le jeu à votre place.

## Utiliser le mod

Ouvrez le téléphone du personnage et sélectionnez **YouTube**.

| Commande | Action |
| --- | --- |
| Croix directionnelle | Déplacer le focus ou faire défiler la page |
| A | Cliquer sur l’élément sélectionné ; sans sélection, lecture/pause |
| B | Fermer directement l’app YouTube |
| X | Couper ou réactiver le son de la vidéo |
| Y | Aller à un champ de recherche YouTube |
| Clavier | Flèches, Entrée, Retour arrière/Échap pour l’historique quand la page le permet, K pour lecture/pause, M pour le muet |

Le site YouTube normal est utilisé, avec son propre player, ses règles et ses éventuelles demandes de connexion. Les popups/fenêtres externes sont bloqués. Le son est celui de WebView2/Windows ; il n’est pas spatialisé dans GTA.

## Compiler et créer l’archive sous Windows

Installez :

- Visual Studio 2022 Build Tools avec le composant **MSVC x64** ;
- Rust stable avec Cargo ;
- PowerShell 5.1 ou plus récent.

Puis, à la racine du dépôt :

```powershell
.\tools\build.ps1
```

Le script :

1. compile `plugin/src/vise_youtube.c` en `vise-youtube.asi` avec MSVC `/W4 /WX` ;
2. compile le host Rust/WebView2 avec `cargo build --release --locked` ;
3. assemble le mod et l’installateur ;
4. crée `out/vise-youtube-0.1.0-windows-x64.zip` ;
5. crée `out/SHA256SUMS.txt` avec l’empreinte SHA-256 de l’archive.

Pour choisir un autre dossier de sortie :

```powershell
.\tools\build.ps1 -OutputDirectory "D:\Builds\vise-youtube"
```

## Pipeline GitHub Actions

Le workflow [Build installable mod](.github/workflows/build.yml) s’exécute sur les pull requests, sur `main` et manuellement. Il utilise un runner `windows-latest`, vérifie les manifestes et le JavaScript, lance Clippy, compile les deux composants et publie l’archive comme **artifact de workflow**.

Pour récupérer l’archive sans compiler localement : ouvrez l’exécution Actions correspondante, puis téléchargez l’artifact `vise-youtube-installer`. Le workflow ne publie pas automatiquement de release GitHub.

## Organisation

```text
mod/herve-brun.vise-youtube/   Mod et app YouTube à installer
  scripts/vise_youtube_runtime.luau
  scripts/vise_youtube/apps/youtube/
  scripts/vise_youtube/sdk/
plugin/                       Plugin C VISE et SDK public vendored
host/                         Host Rust/WebView2 et capture JPEG
installer/                    Installateur direct et mode Keystone
tools/                        Build et packaging Windows
.github/workflows/            Compilation et artifact ZIP
```

Les identifiants `vise_youtube.*`, les dossiers et les binaires sont séparés de ceux de phone-kit afin de pouvoir installer les deux sans partager leurs événements, frames ou profils WebView2.

## Limites connues

- La capture phone-kit produit des JPEG jusqu’à environ 30 images/s ; la fréquence réelle dépend du PC, de WebView2 et du jeu.
- YouTube peut changer ses pages, ses domaines ou ses contrôles. La liste d’URL autorisées est volontairement limitée aux domaines YouTube/Google nécessaires ; elle pourra devoir être mise à jour.
- Les fenêtres externes sont bloquées et tous les contrôles du site mobile ne sont pas garantis avec la manette.
- Le render target et les natives utilisés par phone-kit doivent être validés avec votre version exacte de VODKA/VISE.
- Le profil `%LOCALAPPDATA%\vise-youtube\WebView2` peut contenir une session YouTube : ne le partagez pas et ne l’intégrez pas à une archive.
- Aucun test dans GTA/VODKA n’a été effectué dans l’environnement de développement Linux.

En cas de problème, consultez `vise.log` et `vise_youtube_host.log` dans le dossier de `vodka.exe`.

## Licences et origine

Le projet est dérivé de **phone-kit 0.3.0**, commit `68df9af4c6cd1683506b50d72fdfa47049b6f77d`, distribué sous **MIT OR Apache-2.0**. Les modifications ajoutent le mode YouTube, le bridge de contrôles, les identifiants propres au mod et le pipeline d’installation.

Les textes de licence et les notices sont conservés dans `LICENSE-MIT`, `LICENSE-APACHE`, `NOTICE.md` et `NOTICE-phone-kit.md`. Le SDK public VISE vendored conserve sa propre licence. Aucun fichier du jeu, asset Rockstar ou exécutable de lanceur n’est inclus.
