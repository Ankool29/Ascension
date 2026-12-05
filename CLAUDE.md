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
- `scripts/wall.gd` (`Wall`) : paroi de granit de 30 m (profondeur z selon x, y ; grimpeur côté z positif), profil par sections (`angle_at`), blocs de granit naturels (`_facet` : bancs ondulés et inclinés `_bands`/`_band_at`, joints verticaux par séries `_vj`/`_vj_on`, repère déformé par du bruit, avancée `_block_v` avec petites écailles penchées, joints fermés presque invisibles), diaclases (`JOINTS`), fissure, vires (`LEDGES`). Fenêtre sculptée de 8 m qui suit le grimpeur sur ±30 m (`track` la recalcule en arrière-plan dans un `Wall` auxiliaire puis `_adopt`, `recenter_now` au départ, `version` change ; état des prises gardé par position dans `_state`) : carte de hauteur et de couleur (`_bake`, `depth` lit la carte, `base_depth` = roche nue, flancs compris), prises tirées d'après l'endroit (`_rng`, difficulté `_fill_chance`, pans lisses `_smooth`), prises naturelles (`_detect_natural`, forme -1) et sculptées (`_stamp`, formes `SHAPE`, qualité bonne/moyenne/friable/bac, teinte, friables cachées jusqu'à `reveal`, magnésie `chalk`, `_paint`), grilles déplacées par `shaders/rock.gdshader`, appuis de roche partout (`grip_at` lit la forme : rebord, latérale, lisse/adhérence ; `add_contact` en fait une prise de forme -2, qualité `LISSE` pour rien à tenir), anneaux de surbrillance, prises qui cèdent (`break_hold`). Hors fenêtre : bandes (`_build_strip`, 5 cm jusqu'à ±14 m, 8 cm jusqu'à ±32 m, 14 cm jusqu'à ±56 m), cartes de hauteur (`flank_depth` ; la falaise reste de face jusqu'à `FLANK_X` = 31 m puis tourne vers l'arrière) et de couleur (`rock_color`) cuites en parallèle et rendues par le même `rock.gdshader` que le couloir ; les mêmes blocs sur toute la falaise ; corniche du sommet (`summit_point`, `_build_summit`).
- `scripts/climber.gd` (`Climber`) : départ à l'abscisse voulue (`reset(x)`), suit la fenêtre (`wall.track`, prises retrouvées par `find_at`), quatre membres pilotés au stick (position), saisie au relâché (`can_reach`, `_candidate`, sinon appui de roche `_contact` avec repère coloré par la qualité `_spot_color`, appuis spéciaux `_special` : sol, vire, coincement, adhérence), corps placé automatiquement au centre des appuis ou au stick corps, jeté (`_jete`, `_bonus`), contraintes de longueur et zones anatomiques (`_constrain`, `_zone`, `_local`), profil du buste (`twist`, `_update_twist`, `_root`, allonge `reach`), IK à deux os, répartition du poids et fatigue par membre (couleur), secouer, chute en pantin (points et liens), pitons (`piton_action`, `_piton_spot`), relais et suspension à la corde (`hanging`, `clipped`, `_end_catch`).
- `scripts/climber_look.gd` (`ClimberLook`) : apparence du grimpeur : corps MakeHuman `models/climber.glb` (fabriqué par `assets_src/make_climber.py`, 23 os posés un à un par `render` d'après la pose du jeu : buste enchaîné, coudes et genoux recalculés aux proportions du modèle, doigts fermés sur la prise), vêtements et fatigue dans `shaders/body.gdshader`, équipement (casque, sac, baudrier, pitons) ; `Climber._render` lui passe la pose.
- `scripts/mountain.gd` (`Mountain`) : la montagne dessinée à la main (`height` : vallée devant, marche de la barre cachée derrière la paroi via `zf`/`cliff`, plateau `_back`, cône du sommet `_cone`, neige), maillage lointain 16 m percé (`hole`) et tuiles fines 2 m autour du joueur (`follow`), sapins en MultiMesh, `altitude` affichée.
- `scripts/walker.gd` (`Walker`) : marche (stick relatif à la caméra, pentes, éboulis, blocage par la paroi et son bord, `can_climb`), démarche à pieds posés (`_step_feet`, `_pose` : arc du pied, talon, bassin, épaules, bras, respiration) posée sur `ClimberLook`.
- `scripts/rope.gd` (`Rope`) : pitons plantés (6 par essai) et corde du sol au baudrier.
- `scripts/sticks.gd` (`Sticks`) : quatre sticks multitouche en bas de l'écran le stick corps au centre (`BODY`), le bouton œil (`EYE`) et le bouton piton (`PITON`) ; en marche (`walking`) : stick `WALK` et bouton `CLIMB` ; ailleurs, caméra (un doigt) et zoom (deux doigts).
- `scripts/main.gd` : modes marche / escalade (`_walk_at`, `_start_climb`, retour en marche en haut de la paroi), décor (ciel `shaders/sky.gdshader`, brume, crêtes lointaines, blocs `_boulder`), caméra à la troisième personne et caméra d'étude (`_study`), interface (altitude, messages, Recommencer).
- `shaders/style.gdshaderinc` : style unique (palette en sRGB, touches peintes `st_paint`, cellules `st_cells`, lumière trois tons et ombres bleues `st_light`), inclus par rock, terrain, toon et body. Aucune photo.
- `scripts/toon.gd` (`Toon`) : matériaux cel shading ; `shaders/toon.gdshader` (données d'instance des prises : fissure, magnésie), `shaders/outline.gdshader` (contour en coque inversée, épaisseur en mètres) ; `Toon.terrain` → `shaders/terrain.gdshader` (herbe, éboulis, roche dessinés et neige selon COLOR et la pente).

## Ailleurs
- `docs/CONCEPTION.md` : décisions de conception. `docs/ETAPEx.md` : cahiers d'étape. Lis seulement le cahier de l'étape en cours.

## Test
Le joueur teste sur téléphone : `git pull` puis ouverture dans l'éditeur Godot Android.
Claude peut lancer Godot 4.5 sous Xvfb (rendu Mobile via Vulkan lavapipe, paquet mesa-vulkan-drivers) pour vérifier et faire des captures.
