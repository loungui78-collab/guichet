# Diagrammes du projet GUICHET

Ces diagrammes sont écrits en Mermaid : GitHub les affiche directement.

## 1. Diagramme de classes

```mermaid
classDiagram
    class Event {
        +int schema_version
        +int temps_sim
        +int run_id
        +str config
        +float ts_reel
    }
    class Retrait {
        +str agent
        +str agence
        +float montant
    }
    class EtatCaisse {
        +float reserves
        +float retraits_cumules
    }
    class DecisionLLM {
        +str agent
        +float croyance_chute
        +float anticipation_autres
        +str action
        +str justification
    }
    class Message {
        +str emetteur
        +str destinataire
        +str texte
        +bool parle_de_la_caisse
    }
    class Article {
        +str source
        +str texte
        +str biais
    }
    Event <|-- Retrait
    Event <|-- EtatCaisse
    Event <|-- DecisionLLM
    Event <|-- Message
    Event <|-- Article

    class Caisse {
        +float depots
        +float reserves
        +float retraits_cumules
        +effondree() bool
        +retirer(montant) float
    }
    class DeposantRegles {
        +int idx
        +str agence
        +float depot
        +bool rumeur
        +float seuil
        +decider(t, taux_panique) float
    }
    class DeposantMonde {
        +int idx
        +str prenom
        +str profil
        +float depot
        +bool rumeur
        +bool info
        +list voisins
        +int incidents
        +noter(t, type, texte)
        +recevoir_presse(t, source, texte)
        +recevoir_message(t, de, texte, parle_caisse)
        +parler(t, voisin)
        +decider(t, taux_panique) float
    }
    class Memoire {
        +ajouter(config, run, agent, t, type, contenu)
        +effacer(config)
        +derniers(config, run, agent, type, k)
    }
    class Simulation {
        <<module>>
        +executer(config, fabrique, n_runs, hook)
        +publier(topic, evt)
    }
    class MondeSocial {
        <<module>>
        +hook(t, agents, run, config)
        +PRESSE
        +EXPOSITION
    }
    class Pont {
        <<module bridge.py>>
        +mode live ou replay
    }
    class MondeGodot {
        <<Godot>>
        +traiter(message)
        +dessiner()
    }
    class Citoyen {
        <<Godot>>
        +pos
        +etat
        +bulle
    }

    Simulation --> Caisse : met à jour
    Simulation --> DeposantRegles : orchestre
    Simulation --> DeposantMonde : orchestre
    Simulation ..> Retrait : publie
    Simulation ..> EtatCaisse : publie
    MondeSocial --> Simulation : hook appelé à chaque pas
    MondeSocial ..> Article : publie
    MondeSocial ..> Message : publie
    DeposantMonde --> Memoire : lit et écrit
    DeposantMonde ..> DecisionLLM : publie
    Pont ..> Event : relaie depuis Kafka
    MondeGodot "1" *-- "20" Citoyen
    Pont --> MondeGodot : WebSocket
```

## 2. Architecture et communication entre composants

```mermaid
flowchart LR
    SIM["simulation_monde.py<br/>agents LLM + monde social"] -->|"retraits, etat_caisse, decisions, messages, presse"| K[("Kafka")]
    SIM <-->|"souvenirs des agents"| PG[("PostgreSQL<br/>memoire_agent")]
    SIM <-->|"prompts et réponses JSON"| OL["Ollama<br/>llama3.2:3b"]
    K -->|"consommation"| BR["bridge.py<br/>live ou replay"]
    BR -->|"WebSocket :8765"| GD["Godot<br/>monde animé"]
```

## 3. Séquence d'un jour simulé

```mermaid
sequenceDiagram
    participant E as executer
    participant H as hook (monde social)
    participant A as DeposantMonde
    participant M as Memoire (PostgreSQL)
    participant L as Ollama
    participant K as Kafka
    participant C as Caisse

    E->>H: hook(t, agents, run, config)
    H->>K: Article (presse)
    H->>A: recevoir_presse()
    A->>M: noter(presse)
    H->>A: parler(voisin)
    A->>M: souvenirs
    A->>L: prompt de conversation
    L-->>A: texte en JSON
    H->>K: Message
    H->>A: recevoir_message() chez le voisin
    E->>A: decider(t, taux_panique)
    A->>M: noter(observation)
    A->>L: prompt de décision
    L-->>A: action en JSON
    A->>K: DecisionLLM
    E->>C: retirer(montant)
    E->>K: Retrait + EtatCaisse
```
