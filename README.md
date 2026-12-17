# GUICHET : panique bancaire dans un monde vivant

Projet 5A IABD « Mondes Vivants » (EIGSI Casablanca).
Auteur : Loungui Liyedia Rael Glarner (binôme : à compléter).

## Objectif

Simuler une panique bancaire avec des agents LLM (déposants) autour d'une Caisse dont les réserves sont suivies par un module comptable déterministe. Les agents conversent, lisent une presse biaisée et se fient à des ragots : on observe si une panique **émerge** et on la compare à une baseline à règles.

## Architecture

| Composant | Rôle |
|---|---|
| `simulation_monde.py` | Agents LLM, conversations, presse, décisions |
| `simulation.py` | Boucle de simulation commune et baseline à règles |
| `caisse.py` | Réserves et retraits (aucun LLM) |
| `events.py` | Contrat d'événements versionné (temps simulé + temps réel) |
| `memoire.py` | Mémoire des agents dans PostgreSQL |
| `bridge.py` | Pont Kafka vers Godot (live ou rejeu) |
| `viz/` | Monde animé sous Godot |
| `analyse.py` | Analyse des décisions LLM |
| `tests/` | 34 tests unitaires (sans Kafka, PostgreSQL ni Ollama) |

Diagrammes de classes, de communication et de séquence : [docs/diagrammes.md](docs/diagrammes.md).
Dette technique et plan de remaniement : [docs/dette_technique.md](docs/dette_technique.md).

## Prérequis

Python 3.11 ou plus, Docker Desktop, Ollama (`ollama pull llama3.2:3b`), PostgreSQL (base `guichet`), Godot 4.

```
pip install confluent-kafka pydantic ollama "psycopg[binary]" websockets pytest
```

## Lancer

```
docker compose up -d
$env:PG_PASSWORD="x"
python bridge.py live
python simulation_monde.py alarmiste
```

Ouvrir `viz/` dans Godot et lancer avec F5 (le pont démarre avant Godot).
Scénarios : `alarmiste`, `rassurant`, `sans_presse`.
Rejouer un run enregistré, sans LLM : `python bridge.py replay monde_alarmiste 0`.

## Tests

```
python -m pytest tests -v
```

## Limites connues

- Un petit modèle (3 milliards de paramètres) est parfois incohérent avec lui-même (croyance de chute élevée mais action « garder ») : ces cas sont comptés.
- Le comportement dépend fortement du prompt (un même modèle donne 0/5 puis 5/5 effondrements selon la formulation).
- 3 à 5 runs par configuration : trop peu pour conclure statistiquement.
