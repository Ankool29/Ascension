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
- `scripts/wall.gd` (`Wall`) : falaise de granit de 30 m (profondeur z selon x, y ; grimpeur côté z positif), profil par sections (`angle_at`), roche lisse `base_depth` (profil, bombements, flancs qui tournent au-delà de `FLANK_X` = 31 m, fissure). La roche fracturée vient de `rock/falaise_mesh.bin` (tuiles de 6 m, deux niveaux de détail, `_build_rock`, `shaders/rockmesh.gdshader` + contour) et sa carte de hauteur 2,5 cm de `rock/falaise_h.bin` (`_load_height` → `_h`, `depth`), toutes deux produites par `assets_src/make_cliff.py` (**augmenter `GEN` après régénération** : cache des prises `user://prises.cache`). Prises = rebords de la roche (`_detect_natural`, 12 % friables) et sortie au sommet ; appui partout (`grip_at`, `add_contact` : indices ≥ `_n_holds`, hors de la grille de recherche, oubliés par `restore`) ; fentes à pitons et herbe par `_seam`. Carte grise de traces en tuiles (`_marks`, `_mark`, `_paint` : magnésie, écailles repérées) lue par le shader de la roche. Vires (`LEDGES`, dans le maillage), anneaux de surbrillance, prises qui cèdent (`break_hold`), corniche du sommet (`summit_point`, `_build_summit`). Retouches de l'éditeur dans la carte de hauteur (`edits`, `_apply_edits`) — invisibles depuis 17b.
- `assets_src/make_pan.py` (roche fracturée : cases, fusion, blocs taillés), `assets_src/make_cliff.py` (falaise du jeu, tuiles, LOD, carte de hauteur via `raster.c`), `assets_src/make_rocks.py` (rochers isolés de la maquette 17a, bruit `vnoise3`). `tools/export_base.gd` exporte `base_depth` dans /tmp/base.bin.
- `scripts/climber.gd` (`Climber`) : départ à l'abscisse voulue (`reset(x)`), quatre membres pilotés au stick (position), saisie au relâché (`can_reach`, `_candidate`, sinon appui de roche `_contact` avec repère coloré par la qualité `_spot_color`, appuis spéciaux `_special` : sol, vire, coincement, adhérence), corps placé automatiquement au centre des appuis ou au stick corps, jeté (`_jete`, `_bonus`), contraintes de longueur et zones anatomiques (`_constrain`, `_zone`, `_local`), profil du buste (`twist`, `_update_twist`, `_root`, allonge `reach`), IK à deux os, répartition du poids et fatigue par membre (couleur), secouer, chute en pantin (points et liens), pitons (`piton_action`, `_piton_spot`), relais et suspension à la corde (`hanging`, `clipped`, `_end_catch`).
- `scripts/climber_look.gd` (`ClimberLook`) : apparence du grimpeur : corps MakeHuman `models/climber.glb` (fabriqué par `assets_src/make_climber.py`, 23 os posés un à un par `render` d'après la pose du jeu : buste enchaîné, coudes et genoux recalculés aux proportions du modèle, doigts fermés sur la prise), vêtements et fatigue dans `shaders/body.gdshader`, équipement (casque, sac, baudrier, pitons) ; `Climber._render` lui passe la pose.
- `scripts/mountain.gd` (`Mountain`) : la montagne dessinée à la main (`height` : vallée devant, marche de la barre cachée derrière la paroi via `zf`/`cliff`, plateau `_back`, cône du sommet `_cone`, neige), maillage lointain 16 m percé (`hole`) et tuiles fines 2 m autour du joueur (`follow`), sapins en MultiMesh, `altitude` affichée.
- `scripts/walker.gd` (`Walker`) : marche (stick relatif à la caméra, pentes, éboulis, blocage par la paroi et son bord, `can_climb`), démarche à pieds posés (`_step_feet`, `_pose` : arc du pied, talon, bassin, épaules, bras, respiration) posée sur `ClimberLook`.
- `scripts/editor.gd` (`Editor`) : éditeur de paroi au doigt (caméra libre, palette de blocs, poser / déplacer / tourner-agrandir / appui long pour supprimer, annuler-refaire, Essayer, Quitter) ; blocs gardés dans `Wall.edits` (`data/voies.json` + copie `user://voies.json`), posés sur `_h_base` par `_apply_edits` / `_edit_dz` (gomme : `_smooth_rock`, prises générées effacées dans `_off`).
- `scripts/rope.gd` (`Rope`) : pitons plantés (6 par essai) et corde du sol au baudrier.
- `scripts/sticks.gd` (`Sticks`) : quatre sticks multitouche en bas de l'écran le stick corps au centre (`BODY`), le bouton œil (`EYE`) et le bouton piton (`PITON`) ; en marche (`walking`) : stick `WALK` et bouton `CLIMB` ; ailleurs, caméra (un doigt) et zoom (deux doigts).
- `scripts/main.gd` : modes marche / escalade / éditeur (`_walk_at`, `_start_climb`, `_enter_editor`, retour en marche en haut de la paroi), décor (ciel `shaders/sky.gdshader`, brume, crêtes lointaines, blocs `_boulder`), caméra à la troisième personne et caméra d'étude (`_study`), interface (altitude, messages, Recommencer).
- `shaders/style.gdshaderinc` : style unique (palette en sRGB, touches peintes `st_paint`, cellules `st_cells`, lumière trois tons et ombres bleues `st_light`), inclus par rockmesh, terrain, toon et body. Aucune photo.
- `scripts/toon.gd` (`Toon`) : matériaux cel shading ; `shaders/toon.gdshader`, `shaders/outline.gdshader` (contour en coque inversée, épaisseur en mètres) ; `Toon.terrain` → `shaders/terrain.gdshader` (herbe, éboulis, roche dessinés et neige selon COLOR et la pente).

## Ailleurs
- `docs/CONCEPTION.md` : décisions de conception. `docs/ETAPEx.md` : cahiers d'étape. Lis seulement le cahier de l'étape en cours.

## Test
Le joueur teste sur téléphone : `jeu Ascension` dans Termux (récupère et copie le projet), puis ▶ dans l'éditeur Godot Android.
Ici : Godot 4.5 dans `/tmp/godot/` (à retélécharger si absent). Toujours `timeout` (< 600 s) et `< /dev/null`.
- Après un nouveau `class_name`, un modèle ou un shader : `--headless --import` d'abord (sinon classe inconnue ou modèle périmé) ; une erreur de syntaxe bloque Godot jusqu'au timeout, la chercher dans la sortie de l'import (`grep "SCRIPT ERROR"`).
- Avant de publier : `--headless --path . -s res://tests/verif.gd` (attendu : « OK »).
- Captures : `xvfb-run` en 540×960 (rendu Mobile, lavapipe), plusieurs vues collées en une seule image (PIL) avant de la regarder. Scripts de capture dans `tools/` (exclu de git) : `v17.gd` (marche, grimpe, proche), `bot3.gd` (robot naïf, `BOTX=x`), `maquette.gd`.
- Régénérer la falaise : `tools/export_base.gd` puis `python3 assets_src/make_cliff.py` (~30 s), puis augmenter `Wall.GEN`.
