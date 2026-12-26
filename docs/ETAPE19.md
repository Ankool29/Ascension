# Étape 19 — Refaire la génération des parois

## Constat (mesuré le 26/12)
- De loin, toujours un mur de pierres : la paroi est un plan découpé en cases, donc plate et quadrillée.
- 3 970 prises, dont **1 135 seulement (29 %) se lisent** sur la roche ; les autres sont des bosses de 2 cm invisibles.
- Une zone de 1 m sur trois (138 sur 392) n'a aucune prise lisible : grandes plaques nues.
- Il reste des trous entre certains blocs, par où l'on voit la montagne.
- Cause commune : on fracture d'abord, puis on cherche où l'on pourrait tenir. Les prises et les voies sont un hasard.

## Ce que fait Cairn
- Peu de rochers de base (14), très travaillés, chaque côté ayant ses fissures ; assemblés à la main.
- Les prises sont voulues : arêtes désignées comme fissure, rebord ou pincée ; d'autres ajoutées sur les parois,
  en relief ou creusées. Leur taille reste celle d'une main même quand le rocher change d'échelle.
- Vraie géométrie, pas de trompe-l'œil : les voies doivent se lire à 50 m.
On ne copie ni ses modèles ni ses parois : seulement cette méthode, automatisée.

## Nouvelle méthode : dans l'ordre d'un ouvreur de voies
1. **Grandes formes** (1 à 4 m de relief) : piliers, dièdres, dalles, toits, cheminées, couloirs, vires irrégulières.
   C'est ce qu'on lit de loin.
2. **Voies** : 5 ou 6 lignes tracées du pied au sommet, chacune avec son caractère (fissure, dalle, dévers, pilier) et
   sa difficulté, des points de repos et des croisements. Entre elles : dur, parfois impossible.
3. **Roche** : rochers taillés de toutes tailles qui **s'interpénètrent** en suivant le sens de la grande forme, au lieu
   de cases posées côte à côte. Zones calmes et zones cassées, pas une texture uniforme.
4. **Prises sculptées** le long des voies, à taille de main : bac, rebord, réglette, écaille, fissure, trou, pincée.
   Chacune a une vraie forme, un trait d'encre et une ombre. Le type se reconnaît à l'œil.
5. **Usure** : arêtes ébréchées, éboulis sur les vires, herbe et coulures aux bons endroits.

## Technique
- Une seule surface continue calculée hors du jeu à 1 cm près, puis allégée là où c'est plat : plus de trous, des
  arêtes nettes, moins de triangles. Même surface pour l'image et pour l'escalade.
- Les prises sont enregistrées par le générateur avec leur type : le jeu ne les devine plus.
- `Climber` ne change pas (paroi toujours lue par `depth(x, y)`). Limite gardée : pas de grotte ni de vrai plafond
  creusé derrière un toit.

## Contrôles automatiques
- Aucun trou ; 100 % des prises lisibles (vrai bord sous les doigts) ; prises de chaque voie à portée les unes des
  autres, du sol au sommet ; pas plus de triangles qu'aujourd'hui (1,2 million).

## Déroulé
- **19a — Maquette** : un pan de 12 × 15 m avec une grande forme, deux voies et les 7 types de prises. Captures de
  loin, à distance de jeu et de près. Rien ne change dans le jeu avant l'accord du joueur.
- **19b — Toute la falaise** dans le jeu, à la place de l'actuelle.
- **19c — Paroi sans voies** : ajoutée à la demande du joueur (« les voies ne font pas naturelles du tout »).
- **19d — Parois à la carte** : le générateur prend une recette (hauteur, forme, roche, voies, difficulté). C'est ce
  qui servira à construire la montagne entière.

## Fait
- 19a (maquette, hors du jeu) : `assets_src/make_paroi.py` — grandes formes, 89 rochers imbriqués réunis par une union
  exacte (`manifold3d`), déformés d'un bloc, puis prises ajoutées ou creusées le long de deux voies (pans restés en
  avant `flake`, pans partis `scoop`, plaques décollées, poches, nervures, fissures), éclats, tremblé final.
  `shaders/paroi.gdshader` (granit, creux) et `shaders/encre.gdshader` (un ruban d'encre par arête vive).
  Contrôles : 0 trou, 108 prises sur 109 avec un vrai bord, écart maximal de 0,69 m sur chaque voie, 98 000 triangles.
- À reprendre en 19b : nervures (pincées) en forme de cristal, quelques plaques encore trop géométriques, types de
  prises pas assez reconnaissables entre eux, aucune montée essayée.
- 19b (dans le jeu) : falaise entière, 6 voies (centrale, dièdre, pilier, poches, grande dalle, directe), 1 027 prises
  typées, 0 trou, 395 000 triangles fins (contre 1,2 million). Blocs aux faces obliques et ébréchées (plus de cubes).
  Relief tassé autour de chaque voie ; plus long mouvement d'une prise à la suivante : 0,64 à 0,99 m. Robot : 9 m en
  moyenne contre 2 m sur l'ancienne falaise ; il n'atteint pas le sommet.
  Corrigé au passage : un membre lâchait quand le meilleur bord des environs était hors de portée (`Climber._contact`).
- 19c (dans le jeu) : plus de voies, de couloirs aplanis ni de prises ajoutées. Feuilles de granit calées sur trois
  directions de cassure, 4 628 bords lus dans la roche, pied plus cassé, toits limités à 20 cm d'un coup.
  Calcul : quatre passages du sol au sommet, plus long mouvement 0,65 à 0,78 m.
  Robot avec fatigue : 4 à 18 m, 10,6 m en moyenne. Sans fatigue : jusqu'à 26 m depuis le sol ; sommet atteint en
  partant de 21 m (x = -15). Jamais du sol au sommet d'une traite. Le robot a changé : pas comparable aux 9 m de 19b.
