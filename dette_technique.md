# Dette technique : état des lieux et plan

| # | Dette constatée | Conséquence | Correction prévue | Priorité |
|---|---|---|---|---|
| 1 | Effets de bord à l'import : le `Producer` Kafka est créé dans `simulation.py`, la connexion PostgreSQL et la lecture de `sys.argv` dans `simulation_monde.py` | Un module ne peut pas être importé sans Kafka ni base de données | Créer ces objets dans des fonctions appelées par le programme principal et les passer aux classes (le RAG le fait déjà : il est créé au premier usage) | Haute |
| 2 | Constantes dispersées (`N_AGENTS`, `T_MAX`, `P_RUMEUR`, `P_CONV`, `K_DOCS`, modèles, ports, noms de topics) | Un réglage se cherche dans plusieurs fichiers | Un fichier `config.py` unique | Haute |
| 3 | Code dupliqué : `simulation_llm.py` et `simulation_monde.py` contiennent chacun un agent LLM et son prompt | Une correction doit être faite deux fois | Garder une seule classe d'agent LLM ; le scénario `sans_presse` remplace l'ancien fichier | Haute |
| 4 | Aucune classe de base pour les déposants | Le contrat (`decider`, `depot`, `rumeur`) n'est écrit nulle part | Classe abstraite `Deposant` | Moyenne |
| 5 | Prompts mélangés à la logique | Difficile de comparer ou versionner les prompts (v1, v2, v3 avec RAG) | Fichier `prompts.py` | Moyenne |
| 6 | Mot de passe, ports et adresses écrits en dur | Risque si le dépôt devient public | Variables d'environnement, lues dans `config.py` | Moyenne |
| 7 | Code mort : `Rumeur` et `Communique` (dans `events.py`), `test_kafka.py`, `__pycache__` | Bruit et confusion | Suppression | Basse |
| 8 | `except Exception` large autour des appels LLM | Les causes des incidents sont perdues | Compter les incidents par type d'erreur et les journaliser | Moyenne |
| 9 | Aucune journalisation (simples `print`) | Débogage difficile | Module `logging` | Basse |
| 10 | Script Godot monolithique (environ 600 lignes) | Difficile à relire et à partager | Séparer en `monde.gd`, `citoyen.gd`, `decor.gd`, `hud.gd` | Basse |
| 11 | Le corpus d'amorçage est écrit en dur dans `corpus.py` | Deux sources possibles (fichier et base) si on modifie l'un sans l'autre | Garder la base comme référence et charger l'amorçage depuis des fichiers texte | Basse |
| 12 | Aucun test automatisé | Une modification peut casser le code sans alerte | Dette acceptée : priorité donnée aux fonctionnalités du socle ; vérification par un run complet | Acceptée |

## Agencement cible du code

```
guichet/
├── README.md
├── docker-compose.yml
├── requirements.txt
├── config.py             constantes et réglages
├── events.py             contrat d'événements
├── caisse.py             domaine : la Caisse
├── memoire.py            persistance PostgreSQL
├── prompts.py            prompts des agents
├── rag.py                RAG sur PostgreSQL + pgvector
├── corpus.py             documents d'amorçage de la table
├── agents/
│   ├── base.py           classe abstraite Deposant
│   ├── regles.py         DeposantRegles (baseline)
│   └── llm.py            DeposantLLM (monde social et RAG)
├── monde/
│   ├── presse.py         scénarios et exposition
│   └── social.py         conversations entre voisins
├── simulation.py         boucle de simulation
├── run_regles.py
├── run_monde.py
├── bridge.py
├── analyse.py
├── evaluer_rag.py
├── docs/
└── viz/                  projet Godot
```

Ordre de remaniement : dettes 1 à 3 d'abord, puis 4 à 6. Après chaque étape, un run complet de simulation confirme que le comportement n'a pas changé.
