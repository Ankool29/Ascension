# Étape 11 — vrais graphismes (plan A, validée)

## Fait : granit photographié
- Texture et relief de granit photographiés (Poly Haven, CC0) dans le shader façon Cairn de la paroi.

## Fait : grimpeur avec un vrai corps humain
- Base : le corps humain de MakeHuman (licence CC0, libre pour un jeu), avec son squelette d'origine
  (colonne, clavicules, bras, avant-bras, mains, cuisses, jambes, pieds, tête).
- Converti hors du jeu (script Python, Blender si besoin) en un modèle `.glb` allégé d'environ 6 000 sommets.
- Dans le jeu, les os suivent la pose déjà calculée : bassin, buste et profil, épaules, coudes, poignets,
  hanches, genoux, chevilles. La jouabilité et les collisions ne changent pas.
- Vêtements peints sur le corps : veste bleue, pantalon gris sombre, chaussons, peau en cel shading avec
  ombres bleues et contour d'encre. La fatigue reste visible : les manches et les jambes du pantalon
  virent à l'orange puis au rouge.
- On garde l'équipement actuel, posé sur le nouveau corps : casque, sac et corde, baudrier, magnésie, pitons.
- Visage simple : yeux qui se plissent à bout de force. Mains qui se ferment sur la prise.
- Chute en pantin : le corps suit les points du pantin, comme aujourd'hui.

## Fait : décor
- Sol, plateau du sommet, flancs de la paroi et blocs texturés (herbe, éboulis, granit photographiés, ombres bleues).
- La paroi tourne en flancs de montagne sur les côtés ; plateau du sommet en pente douce, petite corniche au bord.
- Sac arrondi.

## Reste
- Sapins et ciel de montagne retravaillés.
- Niveaux de détail au loin pour garder 60 images par seconde sur le S25.

## Comment tester
- `maj-ascension`, ouvrir le projet : le grimpeur a un vrai corps. Vérifier bras tendus, profil,
  jambes croisées, pieds sur pointe, et la couleur de fatigue.
