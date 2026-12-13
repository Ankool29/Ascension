# Étape 18 — Animation et graphismes du grimpeur

## But
Le grimpeur doit avoir l'air vivant et lourd, comme dans Cairn. Aujourd'hui il passe d'une pose à l'autre de façon
mécanique : les membres glissent en ligne droite, le corps se recale d'un coup, la tête est figée, et il a une allure
de mannequin.

## Principe
**L'escalade ne change pas.** Le jeu calcule toujours où sont les mains, les pieds et le corps (`Climber`). Une
**couche de présentation** se glisse entre cette pose et l'affichage (`ClimberLook`). Elle lisse, ajoute du retard,
du poids et des gestes, mais elle ne décide jamais si une prise est tenue. On ne casse donc rien de ce qui marche.

## 18a — Les gestes
1. **Trajectoire des membres** : la main décolle de la paroi, décrit un arc, ralentit et vient se poser. Elle ne
   glisse plus sur la roche. Le pied fait de même, en levant le genou.
2. **Mains selon la prise** : doigts ouverts pendant le geste, puis fermés selon ce qui est tenu : crochet sur un bac,
   doigts arqués sur une réglette, paume à plat sur un appui lisse, pincée sur un relief de côté.
3. **Pieds selon l'appui** : pointe sur un rebord, pied à plat en adhérence sur la dalle, carre sur une latérale.
4. **Poids du corps** : le bassin suit avec un léger retard (ressort amorti) et se place au-dessus du pied porteur.
   Au repos, les bras se tendent, le bassin s'éloigne de la paroi et les coudes descendent. On voit le corps
   « s'asseoir » dans ses appuis.
5. **Tête et regard** : la tête suit la main ou le pied qu'on bouge, sinon elle regarde vers le haut. Quand on
   étudie la voie (bouton œil), elle balaie la paroi.

## 18b — Effort et transitions
1. **Fatigue visible** : les membres fatigués tremblent, plus ou moins selon la fatigue, et le souffle s'accélère.
   Secouer un bras devient une vraie secousse, bras pendant.
2. **Mise en paroi et sortie** : en passant de la marche à l'escalade, il pose une main, puis l'autre, puis les
   pieds, au lieu d'apparaître accroché. Au sommet, il se rétablit sur la corniche.
3. **Chute** : il se raidit avant le pantin, puis se rattrape à la corde (balancement, mains vers la corde).

## 18c — Graphismes
1. **Silhouette** : proportions plus fines et plus athlétiques (réglages MakeHuman), mains un peu plus grandes pour
   qu'on lise les doigts, vrais chaussons d'escalade.
2. **Visage** : yeux, sourcils et bouche dessinés à l'encre, mèches qui dépassent du casque. Lisible de loin, sans
   détail réaliste.
3. **Vêtements** : plis peints aux coudes, aux genoux et à la taille qui se creusent quand le membre plie ; veste avec
   col et coutures, pantalon renforcé aux genoux.
4. **Équipement** : sac à dos avec sangles et corde lovée dessus, sac à magnésie qui pend et se balance, mousquetons
   et pitons qui tintent au baudrier (son plus tard).
5. **Style** : même cel shading et même encre que la roche ; contour plus fin vu de loin.

## Vérification
- Pour chaque sous-étape : une courte vidéo (capture image par image) et des captures envoyées avant de pousser.
- Le robot d'escalade doit monter comme avant (preuve que le jeu n'a pas changé).
- Aucune baisse de fluidité notable : la couche de présentation reste légère.

## Hors étape
Son (souffle, chaussons, mousquetons), vibrations, survie, météo : étapes suivantes (`docs/FEUILLE_DE_ROUTE.md`).

## Fait
- 18a : couche de présentation `Climber._present` (corps en retard, assis au repos, membres décollés qui reviennent
  en arc, regard) ; `ClimberLook` : tête et cou tournés vers `look_at_p`, doigts selon `grip` (crochet, arqués, à
  plat) fermés progressivement ; pied à plat en adhérence. Robot : monte comme avant.
- 18b : souffle selon la fatigue, corps et coudes/genoux qui tremblent à bout, bras secoué qui se secoue, mise en
  paroi (corps en retrait, mains posées à tour de rôle), rétablissement au sommet (corps qui passe la corniche, pieds
  qui remontent, paumes à plat), pendu à la corde : mains sur la corde. Pas fait : raidissement avant la chute.
- 18c : silhouette d'homme jeune, musclé et sec (cibles MakeHuman dans `make_climber.py`, 3e argument : dossier des
  cibles ; buste gardé à la même taille), mains +12 % ; visage : yeux, sourcils qui se froncent avec la fatigue,
  mèches sous le casque ; plis du tissu et coutures à l'encre, semelle de gomme ; bretelles du sac, sac à magnésie
  qui balance. Bouche peu visible (le contour du modèle dessine déjà les lèvres).
