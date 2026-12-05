# Étape 13 — un seul style, façon Cairn, et une vraie démarche (validée)

## Constat
- Trois rendus qui ne se parlent pas : paroi (photo de granit + encre), terrain (photos d'herbe et d'éboulis),
  grimpeur (aplats). Les photos apportent du bruit réaliste à des échelles différentes : rien n'est cohérent.
- Cairn (direction artistique de Mathieu Bablet) : illustration de bande dessinée en mouvement, formes lisibles,
  couleurs franches, ombres douces en cel shading. Le détail vient de la forme de la roche, pas de la texture.

## Style unique
- **Plus aucune photo.** Une seule palette, définie à un seul endroit, pour tout le jeu.
- **Un seul matériau de roche** pour la paroi, ses flancs, la montagne et les blocs : granit gris chaud en aplats,
  trois tons (lumière, mi-ton, ombre bleutée), facettes portées par la forme, traits d'encre sur les arêtes et les
  fissures, quelques taches peintes (lichen, coulures sombres) à grande échelle.
- **Herbe** : aplats verts doux en larges taches, plus clairs au soleil, touffes simples près du joueur.
  **Éboulis** : taches de cailloux dessinées. **Neige** : blanc chaud, ombre bleue.
- **Lumière** : soleil chaud, ombres bleues partout (roche, terrain, grimpeur), même seuil d'ombre.
- **Profondeur** : brume bleutée de plus en plus forte avec la distance, montagnes lointaines en aplats.
- Le grimpeur garde son rendu (déjà en aplats) ; seuls ses couleurs passent par la palette.

## Démarche
- Pieds posés : le pied d'appui reste collé au sol, l'autre décrit un arc ; talon puis pointe.
- Bassin qui monte et descend deux fois par pas, se balance de côté et tourne ; épaules en sens inverse.
- Genoux toujours un peu fléchis, bras qui se plient au coude en balançant, tête stable.
- Penché en avant selon la vitesse et la pente ; pas plus courts en montée.
- À l'arrêt : respiration, poids qui passe d'une jambe à l'autre. Démarrage et arrêt progressifs, demi-tour en pas.

## Comment tester
- Marcher de la vallée au pied de la paroi, grimper, puis regarder la montagne : tout doit sembler sortir
  du même dessin.

## Fait
- Photos retirées ; palette, touches peintes, encre et lumière communes dans `shaders/style.gdshaderinc`.
- Roche du couloir et roche du terrain (flancs, montagne, blocs) : même granit, mêmes ombres ; herbe en taches,
  gravier semé de cailloux, neige.
- Démarche à pieds posés, bassin, épaules, bras, respiration et petits pas à l'arrêt.
