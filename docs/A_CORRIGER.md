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
- Corrigé : plateau du sommet en aplat avec des éclats de roche qui dépassaient (haut du couloir coupé au niveau
  du plateau) ; la paroi n'était qu'une feuille sans flancs. Sac en boîte remplacé par un sac arrondi.
- À corriger : limite de couleur de fatigue dentelée en haut des cuisses.
- Corrigé : le décalage vertical de la caméra (grimpeur en haut de l'écran) l'abaissait sous le sol (aplat pâle
  et bandes sous le grimpeur).
- Corrigé : marche de robot (pieds qui glissent, corps raide) : démarche à pieds posés.
- À voir : pente en travers à pied (genoux).
- À voir sur téléphone : temps de chargement (relief lointain, sapins) et fluidité des tuiles fines.
- Corrigé : démarcation entre le couloir grimpable et le reste de la paroi : bandes et flancs ont la même couleur
  (blocs, joints, lichens via `rock_color`) et le même rendu que le couloir. De très loin, le couloir reste un peu plus marqué.
- Corrigé : la limite restait visible (couleurs aux sommets, floues) : toute la falaise est maintenant cuite en
  cartes et rendue par le même shader que le couloir.
- À voir sur téléphone : temps de calcul de la fenêtre (quelques secondes ici sur 2 cœurs) et du chargement.
- Robot de test : bloqué vers 1,3 m sur la nouvelle paroi (limite connue du robot, la voie centrale reste garnie).
- Corrigé : hors de la voie d'origine, la falaise tournait déjà de côté dès 8 m (grimpeur de travers, roche floue
  dans l'ombre) et les prises sculptées étaient rares (étouffées par les bords de blocs) : falaise de face sur ±31 m,
  environ une prise sculptée par m² en plus des bords de blocs, bandes de 8 cm jusqu'à 32 m.
- Corrigé : hors de la voie d'origine, presque pas d'appuis pour les pieds : on se pose maintenant partout (ETAPE15).
- À voir sur téléphone : durée du premier lancement (calcul de toute la falaise, puis cache).
- Corrigé : magnésie en gros pavés blancs : petite trace irrégulière de quelques centimètres (`_chalk_spot`).
- Corrigé : arêtes peu visibles sur les pans lisses : trait plus épais et arêtes douces encrées (rock.gdshader).
- Corrigé : crénelage de la falaise : MSAA 4x, cartes filtrées au loin (mipmaps), pente et traits mesurés à l'échelle du pixel, traits trop fins estompés.
- Étape 17b : la falaise est un maillage de roche fracturée. À voir : l'éditeur pose encore ses blocs dans la
  carte de hauteur seulement (ils se tiennent mais ne se voient plus) : à refaire en 17c (poser des blocs de roche).
- À voir : plus de prises sculptées (bacs de repos, prises de départ) : seulement les rebords de la roche et
  l'appui partout ; l'écaille friable repérée se voit par une tache rousse sous le rebord.
- À voir sur téléphone : fluidité avec 1,2 million de triangles (tuiles fines dans les 18 m seulement).
- Corrigé : grandes plaques vert-bleu à motif d'alvéoles sur la falaise : la marche du relief cachée derrière la
  paroi passait devant la roche là où les blocs reculent. Marche repoussée à 5 m derrière, facettes limitées à 30 cm
  de creux, herbe seulement sur les vrais replats et par touffes.
- Corrigé (audit du 26/12) : à-coup à chaque prise touchée ou cassée (cartes de toute la falaise renvoyées) : traces
  en tuiles ; à-coup de marche au passage d'une tuile de terrain : une tuile par image.
- Corrigé : l'appui laissé par un pied devenait une prise pour les mains ; une écaille cassée se reprenait au même
  endroit ; pied à plat sur la dalle presque jamais montré ; tête tournée vers la paroi en marche ; « Recommencer »
  juste après le sommet renvoyait en haut ; prises décollées de la roche après avoir annulé un bloc de l'éditeur ;
  marche arrêtée d'après la roche lisse et non la vraie roche.
- À voir : certaines prises signalées sont de légers bombements qu'on ne lit pas à l'œil sur la roche.
- À voir : une écaille qui cède ne change pas la roche affichée (seule sa trace disparaît).
- Corrigé (étape 19) : trous entre les blocs, prises invisibles, effet mur de pierre : falaise refaite.
- Corrigé (19c) : voies en « échelle » : plus aucune voie ni prise ajoutée, la roche se fend et on lit ses bords.
- À voir (19c) : aucune montée complète prouvée par le robot ; difficulté et lisibilité à juger au doigt ; fluidité et
  temps de chargement sur le téléphone (maillage de 31 Mo contre 20).
- Corrigé : mains qui n'agrippaient pas (doigts 8 à 17 cm dans la roche, main raide au bout de l'avant-bras) : poignet qui se
  plie, doigts refermés par-dessus le bord lu dans la roche ; pieds posés sur le bord ; tronc, tête, coudes et genoux
  restent hors de la roche. Affichage seulement, règles de grimpe inchangées.
- Corrigé : poses impossibles (cheville tordue, bras à travers un bombement, avant-bras étiré, mains trop croisées). Chaque
  membre posé cherche maintenant sa pose (articulations, longueur des os, roche) et le corps du jeu lui-même s'écarte de la
  roche. Contrôle `tests/poses.sh` : 95 % de poses fautives avant, 9 % après (438 poses) ; hauteur du robot inchangée.
- À voir : 9 % de poses encore fautives : jambe ou pied qui entre de 5 à 10 cm, main qui flotte au-dessus de sa prise dans un
  angle serré ; genou qui saute parfois d'un coup.
- À voir : rythme et fluidité des gestes : à juger après cette correction.
