# Étape 17 — falaise construite comme dans Cairn (à valider)

## Pourquoi c'est grossier aujourd'hui
- La roche est une grille plate soulevée par une carte de hauteur (2,5 cm près du grimpeur, 10 cm ailleurs) :
  pas de vrais volumes, pas de surplombs sous les blocs, arêtes molles, et les détails dessinés par le shader
  scintillent (crénelage).

## Ce que fait Cairn (breakdown de leur artiste technique)
- Une petite gamme de **rochers modulaires** sculptés, avec des variantes d'échelle, **assemblés à la main**
  (kit bashing) ; densité de triangles très élevée : « on ne peut pas tricher », la voie doit se lire à 50 m.
- Les arêtes prenables sont **marquées** dans un éditeur de paroi (« configurations d'escalade ») ; des prises
  modulaires (bacs…) sont plaquées sur la roche.
- Pas d'UV : **projection procédurale** (biplanaire), au moins trois couches (roche, saleté, lichen), herbe,
  roche sur roche et neige posées automatiquement selon l'orientation.

## Ce qu'on fait (adapté au téléphone)
1. **Une bibliothèque de 10 à 12 rochers de granit**, fabriqués hors du jeu (Blender en script, ou Python) :
   blocs fracturés, arêtes chanfreinées, écailles, fissures, dalles, toits ; 3 niveaux de détail chacun.
   Chaque rocher porte ses **arêtes prenables** calculées une fois (position, direction, qualité).
2. **La falaise est assemblée** avec ces rochers qui s'emboîtent (rotation, échelle, enfoncement variés),
   d'abord par un tirage fixé, puis retouchable dans l'éditeur (on pose des rochers au lieu de tampons).
3. **Rendu** : de vrais volumes → arêtes nettes que l'anticrénelage traite bien ; contours d'encre sur la géométrie ;
   couleurs par projection procédurale (granit, saleté, lichen) ; herbe sur les dessus, neige en altitude.
   Détail fort près du grimpeur, simplifié au loin, pour tenir 60 images par seconde sur le S25.
4. **Escalade inchangée côté jeu** : la carte de hauteur sert encore aux mains et aux pieds, mais elle est
   **calculée depuis les rochers** (une fois, mise en cache) ; les arêtes marquées donnent les prises, l'appui
   « partout » reste.

## Découpage
- 17a : la bibliothèque de rochers et **une maquette d'un pan de 10 m** assemblé, en captures, pour valider le rendu
  avant de toucher au jeu.
- 17b : toute la falaise en rochers, carte de hauteur et prises tirées des rochers, cache.
- 17c : l'éditeur pose des rochers ; plus tard, les autres barres de la montagne avec la même bibliothèque.

## Fait
- 17a : après la maquette en rochers empilés (« mur de pierre sèche »), la falaise est une **roche fracturée**
  (`assets_src/make_pan.py`) : colonnes aux bords inclinés, bancs propres à chaque colonne, joints, fractures
  obliques ; les cases voisines sont souvent **fusionnées** (mêmes plans de taille, joint invisible) ; chaque bloc est
  un prisme convexe taillé à l'avant par des plans ; joints ouverts chanfreinés.
- 17b : `assets_src/make_cliff.py` pose cette roche sur la roche lisse du jeu (`Wall.base_depth`, exportée par
  `tools/export_base.gd`), ajoute les vires, écrit `rock/falaise_mesh.bin` (tuiles de 6 m, fines de près, allégées
  au-delà de 18 m) et `rock/falaise_h.bin` (carte de hauteur tirée du maillage). Le jeu charge les deux ; les prises
  sont les rebords de la roche (dont 12 % friables), plus aucune prise sculptée. Pour régénérer : exporter la base,
  lancer le script, augmenter `Wall.GEN`.
