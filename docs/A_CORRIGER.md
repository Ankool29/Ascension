# À corriger

- Réglages de fatigue (seuils, vitesses) estimés sans essai au doigt : à ajuster après les essais sur téléphone.
- Les membres peuvent traverser légèrement la paroi (pas de collision des bras et jambes, seulement des mains et pieds).
- Le pantin de chute ne se cogne qu'à la paroi et au sol (pas aux prises).
- Fatigue à mi-chemin : la couleur passe par un gris terne entre le bleu de la veste et l'orange.
- Corrigé : avec la roche en blocs, le corps tremblait (normale et profondeur prises au point exact, qui sautent
  d'une facette à l'autre). Le corps utilise maintenant une surface lissée (`smooth_depth`, `smooth_normal`)
  et ne rentre pas dans la roche (`max_depth`).
- Corrigé : saisie mesurée le long de la paroi (la profondeur des blocs empêchait de saisir), prises allumées
  toujours atteignables au stick, viser une prise tout en bas ne fait plus secouer le bras.
- Corrigé : bras qui rougissaient en quelques secondes au départ : le coût du bras plié (blocage) ne comptait pas le
  poids réellement porté ; il est maintenant proportionnel à la charge. Jambes : seuil de fatigue relevé (0,4 → 0,5).
- Corrigé : prises hors de portée immédiate mais atteignables en se redressant sur les jambes : elles s'allument et
  se saisissent (`_push_room`). Zone du stick des mains élargie vers le bas (repos 0,15, rayon 0,78), saisie à 30 cm.
- Corrigé : secouer un bras demandait de trouver le bord exact du stick. Pour les bras, tout le bas du stick secoue
  (0,25 s) ; pour les pieds, toujours le bord du bas.
- À corriger (vu au sommet) : le plateau du sommet est un aplat vert sans texture, avec des éclats de roche qui
  semblent flotter ; bord de paroi en marches. À reprendre avec le décor (sol, rochers, herbe texturés).
- À corriger : sac du grimpeur encore en boîte ; limite de couleur de fatigue dentelée en haut des cuisses.
