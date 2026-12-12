# Étape 16 — éditeur de paroi (validée)

## Idée
- La paroi générée sert de point de départ ; le joueur la retouche dans le jeu, sur le téléphone, en posant des
  blocs comme les développeurs de Cairn assemblent leurs rochers et ajoutent leurs prises à la main.
- Les retouches sont gardées à part (fichier de voie) et reposées sur la paroi au chargement : la paroi générée et
  son cache ne changent pas, seules les zones retouchées sont recalculées (rapide).

## Mode éditeur
- Bouton « Éditer » (marche, au pied de la falaise) : caméra libre devant la paroi (un doigt : déplacer, deux
  doigts : zoom), grimpeur caché.
- Palette de blocs en bas de l'écran :
  - rebord (court, long), bac, écaille (friable ou non), pincée, réglette, trou (bidoigt) ;
  - fissure (segment à tracer du doigt), dièdre, toit (petit surplomb), vire (terrasse) ;
  - lissage (gomme : efface prises et petits reliefs), creusement / bombement doux (pour modeler un pan).
- Toucher la paroi : pose du bloc choisi, plaqué sur la roche ; glisser : déplacer ; deux doigts : tourner et
  agrandir ; appui long : supprimer. Annuler / refaire.
- Chaque bloc pose sa forme dans la carte de hauteur (même méthode que les prises actuelles), donc il se voit
  avec les traits d'encre et donne un appui de la bonne qualité.
- Bouton « Essayer » : on grimpe tout de suite la voie retouchée ; retour à l'éditeur au même endroit.

## Sauvegarde et partage
- Les retouches sont enregistrées dans le projet (`data/voies.json`), en clair : je peux les relire, et elles
  restent si on régénère la paroi. Pour me les envoyer : pousser le fichier sur GitHub depuis Termux
  (je donnerai la commande), ou me l'envoyer en pièce jointe.

## Comment tester
- Éditer une zone lisse, poser quelques rebords et une fissure, Essayer, grimper la voie, relancer le jeu :
  les retouches sont toujours là.

## Fait
- Bouton « Éditer » au pied de la falaise et en paroi ; quatorze blocs ; gestes au doigt ; annuler / refaire ;
  Essayer (départ au pied, à l'endroit regardé) ; Quitter (retour à pied).
- Retouches dans `data/voies.json` (et copie dans l'appli) ; la commande de mise à jour ne doit pas l'effacer
  (`--exclude data/`).
- Pas encore : écaille friable (l'écaille posée est solide), vire posée sans repos spécial (on y tient comme sur un bac).
