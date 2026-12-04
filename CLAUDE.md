# Ascension — notes pour Claude

Jeu mobile d'escalade et de survie en 3D, inspiré de Cairn : on pilote chaque membre du grimpeur.
Godot 4.5, GDScript, cible mobile (Galaxy S25 Ultra, portrait). Le joueur parle français : réponses, commentaires et docs en français.

## Façon de travailler
- Applique la skill `ponytail` si elle est disponible : plus petit changement qui règle le problème.
- Aucun code sans cahier d'étape validé par le joueur.
- Ne lis que les fichiers utiles à la tâche. Commence par ce plan, pas par une exploration du dépôt.
- Réponses courtes : ce qui a changé et comment le tester, sans récapituler chaque étape.
- Mets à jour `docs/A_CORRIGER.md` quand un défaut connu est corrigé ou découvert.

## Plan du code
- `scripts/wall.gd` (`Wall`) : paroi de 30 m (profondeur z selon x, y ; grimpeur côté z positif), profil par sections (`angle_at`), strates (`_strata`, `lip_y`), fissure, vires (`LEDGES`), prises en relief de roche (qualité bonne/moyenne/friable/bac, forme `hold_shape`, un MultiMesh par forme, teinte `hold_color`, friables cachées jusqu'à `reveal`, magnésie `chalk`, grille de recherche, surbrillance, prises qui cèdent).
- `scripts/climber.gd` (`Climber`) : quatre membres pilotés au stick (position), saisie au relâché (`can_reach`, `_candidate`, appuis spéciaux `_special` : sol, vire, coincement), corps placé automatiquement au centre des appuis ou au stick corps, jeté (`_jete`, `_bonus`), contraintes de longueur et zones anatomiques (`_constrain`, `_zone`, `_local`), profil du buste (`twist`, `_update_twist`, `_root`, allonge `reach`), IK à deux os, répartition du poids et fatigue par membre (couleur), secouer, chute en pantin (points et liens), pitons (`piton_action`, `_piton_spot`), relais et suspension à la corde (`hanging`, `clipped`, `_end_catch`).
- `scripts/rope.gd` (`Rope`) : pitons plantés (6 par essai) et corde du sol au baudrier.
- `scripts/sticks.gd` (`Sticks`) : quatre sticks multitouche en bas de l'écran le stick corps au centre (`BODY`), le bouton œil (`EYE`) et le bouton piton (`PITON`) ; ailleurs, caméra (un doigt) et zoom (deux doigts).
- `scripts/main.gd` : décor, caméra à la troisième personne et caméra d'étude (`_study`), interface (altitude, messages, Recommencer).
- `scripts/toon.gd` (`Toon`) : matériaux cel shading ; `shaders/toon.gdshader` (données d'instance des prises : fissure, magnésie), `shaders/outline.gdshader` (contour en coque inversée, épaisseur en mètres).

## Ailleurs
- `docs/CONCEPTION.md` : décisions de conception. `docs/ETAPEx.md` : cahiers d'étape. Lis seulement le cahier de l'étape en cours.

## Test
Le joueur teste sur téléphone : `git pull` puis ouverture dans l'éditeur Godot Android.
Claude peut lancer Godot 4.5 sous Xvfb (rendu Mobile via Vulkan lavapipe, paquet mesa-vulkan-drivers) pour vérifier et faire des captures.
