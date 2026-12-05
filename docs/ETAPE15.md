# Étape 15 — grimper comme dans Cairn : on se pose partout, la roche décide (validée)

## Ce que fait Cairn (recherches)
- Mains et pieds se posent presque n'importe où : creux, rebords, et même surfaces lisses. Un calcul mesure
  l'effort et la stabilité de la position ; les membres tremblent quand la position est mauvaise.
- Les prises sont des arêtes de la roche, classées par un outil : fissures, rebords (vires), pincées. Plus quelques
  prises ajoutées à la main (grosses « jugs »). Le joueur lit la voie à la forme de la roche, même de loin.
- Murs lisses avec peu de prises, fissures qui font une échelle naturelle, surplombs : la difficulté vient de la forme.

## Ce qu'on change
- **Plus de liste de prises posées à l'avance.** Au relâché, le membre se pose sur le meilleur point de roche
  autour de la cible ; la qualité de ce point vient de la forme locale de la carte de hauteur :
  - rebord avec un creux au-dessus (bord de bloc, vire, écaille) : bonne prise, d'autant meilleure qu'il est profond ;
  - bord tourné de côté : prise latérale ; tourné vers le bas : inversée (seulement en poussant vers le haut) ;
  - bosse saillante : pincée ; fissure et diaclase : coincement ;
  - roche lisse : pour les pieds, adhérence d'autant meilleure que la paroi est couchée ; pour les mains,
    presque rien (tremblement rapide).
- Les pieds trouvent donc toujours quelque chose : un rebord, ou au pire de l'adhérence.
- La qualité règle la fatigue et le tremblement, comme aujourd'hui (bonne, moyenne, mauvaise, bac).
- **Repère** : l'anneau sous la cible montre le point choisi et sa qualité par sa couleur (comme le carré de Cairn).
- On garde quelques prises taillées en plus (bacs de repos, écailles friables), et la magnésie sur les points tenus.
- La forme de la roche est travaillée pour se lire : marches nettes entre blocs, rebords francs dans le dévers,
  grands pans lisses en dalle, fissures et diaclases.

## Comment tester
- Grimper hors de la voie d'origine : les pieds trouvent toujours un appui ; les mains cherchent les rebords.
- Dans la dalle, les pieds tiennent en adhérence ; sur un pan lisse vertical, les mains ne tiennent pas.

## Fait
- Au relâché, s'il n'y a pas de prise sous le geste : appui de roche choisi par la forme (`Wall.grip_at`) :
  rebord profond = bac, rebord = bonne, petit rebord = moyenne, rien = lisse (main : presque rien ;
  pied : adhérence moyenne sur la dalle, lisse ailleurs). Les prises existantes (bords de blocs, taillées) restent.
- Repère sous la cible coloré : vert bac, jaune bonne, orange moyenne, rouge lisse.
- Robot « joueur naïf » (`tools/bot3.gd`, vise au-dessus sans regarder) : presque toutes les saisies réussissent,
  au centre comme sur les côtés (il tombe vers 3–4 m par maladresse).
- Roche plus naturelle (demande du joueur : moins de formes marquées) : plus de cellules régulières ;
  bancs ondulés et un peu inclinés, joints verticaux qui ne traversent que quelques bancs, tracés sinueux ;
  la plupart des joints affleurent (trait à peine visible), seules les vraies marches marquent ; petites écailles
  courtes et penchées, arrondies, qui donnent les prises ; dalle plus lisse, dévers plus découpé.
- Bords de blocs non peints, beaucoup moins de prises taillées (voie d'origine 35 %, ailleurs 4 à 30 %),
  écailles friables plus rares.
- Robot naïf : monte d'environ 4 m en 30 s au centre et à 10 m, fatigue vers 20 %.
- Falaise sculptée calculée une seule fois (±30 m) et gardée en cache sur le téléphone : plus d'attente quand on se
  déplace ; premier lancement plus long (ici 56 s sur 2 cœurs), ensuite chargement plus rapide qu'avant.
- Traits d'encre fins sur les arêtes et dans les creux (courbure de la roche) pour lire les rebords.
