# GUICHET : panique bancaire dans un monde vivant

Projet 5A IABD « Mondes Vivants » (EIGSI Casablanca).
Auteur : Loungui Liyedia Rael Glarner (binôme : à compléter).

## Objectif

Simuler une panique bancaire avec des agents LLM (déposants) autour d'une Caisse dont les réserves sont suivies par un module comptable déterministe. Les agents conversent entre voisins, lisent une presse biaisée, se fient à des ragots et consultent des documents (RAG). On observe si une panique **émerge** et on la compare à une baseline à règles.

## Architecture

| Composant | Rôle |
|---|---|
| `simulation_monde.py` | Agents LLM, conversations, presse, consultation de documents, décisions |
| `simulation.py` | Boucle de simulation commune et baseline à règles |
| `caisse.py` | Réserves et retraits (aucun LLM) |
| `events.py` | Contrat d'événements versionné (temps simulé et temps réel) |
| `memoire.py` | Mémoire des agents dans PostgreSQL (extension pgvector) |
| `rag.py`, `corpus.py` | RAG : documents du monde stockés dans PostgreSQL (table `rag_passages`), recherche par distance cosinus pgvector ; `corpus.py` amorce la table |
| `evaluer_rag.py` | Mesure de la qualité de la recherche (rappel et MRR) |
| `bridge.py` | Pont Kafka vers Godot (en direct ou en rejeu) |
| `viz/` | Monde animé sous Godot |
| `analyse.py` | Analyse des décisions des agents LLM |

Flux Kafka : `retraits`, `etat_caisse`, `decisions`, `messages`, `presse`, `consultations`.

Diagrammes (classes, communication, séquence) : [docs/diagrammes.md](docs/diagrammes.md).
Dette technique et plan de remaniement : [docs/dette_technique.md](docs/dette_technique.md).

## Prérequis

Python 3.11 ou plus, Docker Desktop (Kafka et PostgreSQL avec pgvector), Ollama, Godot 4.

```
ollama pull llama3.2:3b
ollama pull nomic-embed-text
pip install confluent-kafka pydantic ollama "psycopg[binary]" websockets
```

## Lancer

```
docker compose up -d
python bridge.py live
python simulation_monde.py alarmiste
```

Ouvrir `viz/` dans Godot et lancer avec F5 (le pont démarre avant Godot).
Scénarios : `alarmiste`, `rassurant`, `sans_presse`.
Rejouer un run enregistré, sans LLM : `python bridge.py replay monde_alarmiste 0`.
Mesurer le RAG : `python evaluer_rag.py`.
Consulter la base : `docker compose exec pgvector psql -U postgres -d guichet`.

## Limites connues

- Un petit modèle (3 milliards de paramètres) est parfois incohérent avec lui-même (croyance de chute élevée mais action « garder ») : ces cas sont comptés.
- Le comportement dépend fortement du prompt : un même modèle donne 0/5 puis 5/5 effondrements selon la formulation.
- 3 à 5 runs par configuration : trop peu pour conclure statistiquement.
- Le modèle d'embedding est surtout entraîné sur l'anglais : sa qualité sur le corpus français se mesure avec `evaluer_rag.py`.
