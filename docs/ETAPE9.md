# Étape 9 — granit sculpté (validée)

## Livraison 1 : roche et prises sculptées
- Couloir de grimpe (x de -3 à 3 m) : carte de hauteur de 2,5 cm (`_h`, cuite au démarrage, ~2 s) et carte de couleur ;
  le shader `rock.gdshader` déplace des grilles planes (tranches de 2,5 m) et calcule la normale au pixel.
  Hors du couloir : surface grossière (`_build_coarse`).
- Granit gris clair moucheté (cristaux dans le shader, estompés au loin) ; feuillets inclinés (bord net en haut
  de chaque feuillet), deux diaclases (fractures verticales sombres), fissure.
- Prises sculptées dans la surface (`_stamp`) : bac, arête, écaille, réglette, cristal, pincée (souvent sur une
  diaclase). Les arêtes se calent sur les bords de feuillets. Vires sculptées elles aussi (`_ledge_stamp`).
- Teinte légère par qualité, magnésie et écailles repérées peintes dans la carte de couleur (`_paint`).
- Surbrillance : anneaux autour des prises à portée (`set_lit`).
- Adhérence : sur la dalle, un pied tient sur la roche lisse (appui `ADH`, prise 0,7), si aucune prise n'est visée.

## Refonte dans l'esprit de Cairn (validée)
- La roche est découpée en grands blocs (Voronoï ~2,1 × 1 m) eux-mêmes taillés en facettes (~0,75 × 0,42 m),
  chacun avec son plan incliné ; joints marqués entre blocs. Arêtes franches mais adoucies sur 3 cm (pas d'escalier).
- Les prises naissent de la géométrie (`_detect_natural`) : là où la roche recule en montant (dessus d'un bloc qui
  avance). Profondeur de la marche > 11 cm : bac ; > 5 cm : bonne ; sinon moyenne. Les prises sculptées ne servent
  plus qu'au départ, au sommet, aux bacs de repos, aux écailles friables et à combler les passages sans prise.
- Pitons : dans un joint entre blocs, une diaclase ou la fissure (`seam_spot`).
- Rendu : cel shading à trois tons, ombres bleutées (roche et grimpeur), encre dans les ruptures de pente,
  liseré clair sur les dessus, texture peinte à larges touches. Cuisson de la carte répartie sur les cœurs.

## Livraison 2 : patine (faite)
- `_patina` (par bandes, sur tous les cœurs) : creux plus sombres et bosses plus claires, coulées en traînées sous les
  rebords (jusqu'à 80 cm), lichens vert-jaune et gris-vert en taches à bords irréguliers, orange rare.
  Les abords des prises restent propres (les grimpeurs les nettoient).
- `_build_grass` : touffes d'herbe dans les diaclases, la fissure, les joints entre blocs et sur les vires.
