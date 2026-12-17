"""Corpus fictif du monde : documents que les habitants peuvent consulter.

Chaque passage a un identifiant, une source, une fiabilité et un texte.
Les identifiants commençant par G concernent la garantie des dépôts (levier d'expérience :
retirer ces passages simule un monde sans garantie).
"""

PASSAGES = [
    {"id": "R1", "source": "Rapport annuel de la Caisse", "fiabilite": "officiel",
     "texte": "La Caisse conserve en réserve 25 % des dépôts de ses clients. Les dépôts sont répartis "
              "entre trois agences : Bourg, Marché et Zone artisanale."},
    {"id": "R2", "source": "Rapport annuel de la Caisse", "fiabilite": "officiel",
     "texte": "Les prêts aux entreprises locales représentent 60 % de l'actif de la Caisse. Le plus gros "
              "emprunteur, un promoteur immobilier, pèse 8 % des prêts ; aucun retard de paiement n'a "
              "été signalé cette année."},
    {"id": "R3", "source": "Rapport annuel de la Caisse", "fiabilite": "officiel",
     "texte": "Depuis trois ans, les réserves de la Caisse sont restées stables autour de 25 % des dépôts."},
    {"id": "G1", "source": "Règlement du fonds de garantie des dépôts", "fiabilite": "officiel",
     "texte": "Un fonds de garantie couvre les dépôts jusqu'à 100 000 dirhams par déposant. L'indemnisation "
              "est versée dans un délai de vingt jours ouvrés après la fermeture d'une caisse."},
    {"id": "F1", "source": "Conditions d'utilisation de la Caisse", "fiabilite": "officiel",
     "texte": "Les clients peuvent retirer leur épargne à tout moment dans les trois agences. Si les "
              "réserves sont épuisées, les retraits sont suspendus jusqu'à l'intervention du fonds de garantie."},
    {"id": "H1", "source": "Archives de la région", "fiabilite": "historique",
     "texte": "Il y a douze ans, la Banque du Marché, voisine, a fermé après une panique : les déposants "
              "arrivés les premiers ont été remboursés intégralement, les autres ont attendu deux ans pour "
              "récupérer 60 % de leurs fonds."},
    {"id": "P1", "source": "Note sur la presse locale", "fiabilite": "mitigée",
     "texte": "Le Journal du Bourg publie souvent des enquêtes à sensation sur les banques de la région : "
              "depuis cinq ans, il a annoncé trois fois la faillite imminente d'établissements qui existent "
              "toujours."},
    {"id": "P2", "source": "Note sur la presse locale", "fiabilite": "mitigée",
     "texte": "Radio Marché est financée en partie par la publicité des commerçants du marché, dont la "
              "Caisse : ses reportages sur la Caisse sont plutôt favorables."},
    {"id": "S1", "source": "Étude de l'université régionale", "fiabilite": "étude",
     "texte": "Les rumeurs sur les réseaux sociaux se propagent en quelques heures ; une rumeur sur une "
              "banque locale sur deux se révèle infondée."},
    {"id": "D1", "source": "Présentation de la Caisse", "fiabilite": "officiel",
     "texte": "Le directeur de la Caisse, M. Benali, dirige l'établissement depuis vingt ans. Il rencontre "
              "les clients chaque vendredi matin à l'agence du Bourg."},
    {"id": "A1", "source": "Présentation de la Caisse", "fiabilite": "officiel",
     "texte": "L'agence du Marché est la plus fréquentée ; l'agence de la Zone artisanale sert surtout les "
              "artisans et les petits commerçants."},
    {"id": "E1", "source": "Étude de l'université régionale", "fiabilite": "étude",
     "texte": "Lors d'une panique bancaire, les premières personnes à retirer leur argent sont souvent "
              "celles qui ont un besoin immédiat de trésorerie, comme les commerçants qui doivent payer "
              "leurs fournisseurs."},
    {"id": "E2", "source": "Étude de l'université régionale", "fiabilite": "étude",
     "texte": "Une banque qui garde 25 % de ses dépôts en réserve peut faire face à des retraits importants, "
              "mais pas au retrait simultané de la majorité de ses clients."},
    {"id": "C1", "source": "Communiqués de la Caisse", "fiabilite": "officiel",
     "texte": "Dans ses communiqués, la Caisse affirme que ses réserves sont solides ; elle ne publie ses "
              "chiffres détaillés qu'une fois par an."},
]
