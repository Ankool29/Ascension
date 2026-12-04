# Conception

Jeu d'escalade-survie en 3D inspiré de Cairn (The Game Bakers), pensé pour le téléphone, en portrait.

## Contrôles (validés)
- Quatre sticks dans le bas de l'écran : mains en haut (MG, MD), pieds en bas (PG, PD).
- Toucher un stick lâche la prise du membre ; le membre se surligne de la couleur du stick.
- Le stick donne une position, pas une vitesse : centre = position de repos, bord = membre tendu dans cette direction.
- Relâcher le stick saisit la prise la plus proche si elle est à portée ; les prises atteignables s'allument pendant le geste.
  Sans prise, le membre pend dans le vide.
- Le corps se place tout seul au centre des appuis (poussée automatique) : monter un pied puis le poser fait remonter le grimpeur.
- Un petit stick corps, au centre : il déplace le bassin dans ce que les membres permettent (la poussée automatique
  s'arrête tant qu'on le tient). Un coup sec puis relâcher lance un jeté : élan qui allonge la portée un court instant,
  au prix d'endurance.
- Bouton œil : on étudie la voie (caméra qui recule, glisser pour suivre la voie). C'est le seul moyen de
  repérer les prises friables, qui ressemblent sinon à des prises ordinaires.
- Deux membres libres : l'endurance fond ; trois membres libres : chute.
- Le haut de l'écran sert à voir la paroi : un doigt fait tourner la caméra, deux doigts zooment.

## Endurance (validée)
- Pas de jauge : chaque membre change de couleur (normal → orange → rouge), tremble dans le rouge, puis lâche.
- La fatigue dépend du poids porté par le membre : pieds bien posés et dalle = peu de poids sur les bras ; dévers = beaucoup.
- Les jambes se fatiguent moins vite que les bras ; une prise moyenne fatigue davantage.
- Récupérer : maintenir le stick à fond vers le bas secoue le membre (bras qui pend, comme les vrais grimpeurs).
  Ça ne marche que si les trois autres membres tiennent, et ils portent alors plus de poids.
  Relâcher avant le bord du stick vise une prise basse, sans secouer.

## Repos
- Vires (debout, mains libres), bacs (prises dorées très franches), coincements dans la fissure (lents mais solides).
- Pitons (6), corde du sol au baudrier, chute retenue par le dernier piton, relais où l'on se vache.
- Plus tard : verrou de genou, opposition dans un dièdre, récupérer ses pitons.

## Rendu
- Roche naturelle : strates, prises en relief (bac, rebord, trou, réglette, pincée, écaille), magnésie sur les prises
  déjà tenues.
- 3D en cel shading avec contours (comme le jeu bonsaï), grimpeur en formes simples.

## Plus tard
- Réserve générale d'endurance : elle baisse lentement à chaque effort et à chaque récupération ; chaque membre ne
  récupère que jusqu'à ce niveau. Elle se recharge par un vrai repos (vire, relais) puis en mangeant et en buvant.
- Survie : nourriture, eau, froid, pitons et magnésie limités (étape 2).
