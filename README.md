# vise-youtube

Mods **VISE** (VI Script Extender) pour GTA VI (build 1.0.2.1) : afficher **YouTube sur le téléphone du personnage**.

Deux versions :

| Version | Fichiers | Principe | Plateforme |
| :--- | :--- | :--- | :--- |
| **Simulée** | `youtube_phone.luau` | UI YouTube dessinée en overlay sur l'écran du téléphone (`vise.gameui.phone` + `vise.ui.on_hud`), vidéos fictives | Windows / Linux |
| **Web réelle** | `youtube_phone_web.luau` + `plugins/vise_youtube_web.asi` + `ViseYouTubePlayer.exe` | Un helper WebView2 rend **m.youtube.com** ; le plugin `.asi` hook D3D12 (empreinte texture 512×1024) et injecte les frames **dans la texture même du téléphone** | Windows uniquement |

## Version web réelle — composants

- **`youtube_phone_web.luau`** (à déposer dans `scripts/`) : enregistre l'app « YouTube » sur le téléphone, **F9** active/coupe le flux, les entrées (flèches/Entrée/Échap ou manette) sont relayées au helper via `vise.events` (`yt:cmd`).
- **`vise_youtube_web.asi`** (à déposer dans `plugins/`, avec `ViseYouTubePlayer/` à côté) : plugin C++20 qui hook les vtables D3D12 (`CreateRenderTargetView`, `Barrier`, `ExecuteCommandLists`, `Reset`), détecte la texture 512×1024 du téléphone, y copie les frames reçues du helper, et spawn/kill le helper avec le jeu.
- **`ViseYouTubePlayer.exe`** (C# / WebView2) : rend `m.youtube.com` (user-agent Android, navigation limitée à youtube.com), capture ~15 FPS, stream les frames RGBA 512×1024 sur stdout ; `web/controller.js` navigue dans la page façon manette.

## Installation

1. Installe VISE (voir [letilav0/VISE](https://github.com/letilav0/VISE#install-30-seconds)).
2. Extrais le zip de la release (ou l'artefact CI) :
   - `youtube_phone.luau` et/ou `youtube_phone_web.luau` → dossier **`scripts/`** ;
   - `vise_youtube_web.asi` → dossier **`plugins/`** ;
   - `ViseYouTubePlayer/` → dossier **`plugins/`** (à côté du `.asi`).
3. Lance le jeu : ouvre le téléphone → app **YouTube**, ou **F9**.

## Build from source

- Plugin : `cmake -S native -B build -A x64 -DVISE_SDK_INCLUDE=<chemin sdk VISE>` puis `cmake --build build -C Release` (Visual Studio 2022, Windows SDK).
- Helper : `dotnet publish helper/ViseYouTubePlayer -c Release` (.NET 10 + paquet WebView2).
- La CI GitHub Actions produit un zip prêt à l'emploi à chaque push (artefact) et une release sur les tags `v*`.

## Limites

- La version web est **Windows uniquement** (WebView2, hooks D3D12) et dessine dans la texture du téléphone quand le jeu la rend (téléphone ouvert).
- Les indices de vtable D3D12 suivent la disposition observée sur GTA VI 1.0.2.1 : à re-vérifier si le jeu est mis à jour.
