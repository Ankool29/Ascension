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

## Livraison 2 : patine
- Lichens, coulées sombres sous les reliefs, touffes d'herbe dans les fissures et sur les vires, creux plus sombres.
