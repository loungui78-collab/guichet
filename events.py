import time
from pydantic import BaseModel, Field

SCHEMA_VERSION = 1

class Event(BaseModel):
    schema_version: int = SCHEMA_VERSION
    temps_sim: int
    run_id: int = 0
    config: str = ""
    ts_reel: float = Field(default_factory=time.time)

class Retrait(Event):
    agent: str
    agence: str
    montant: float

class Rumeur(Event):
    emetteur: str
    destinataire: str
    texte: str

class Communique(Event):
    emetteur: str
    texte: str

class EtatCaisse(Event):
    reserves: float
    retraits_cumules: float

class DecisionLLM(Event):
    agent: str
    croyance_chute: float
    anticipation_autres: float
    action: str
    justification: str

class Message(Event):
    emetteur: str
    destinataire: str
    texte: str
    parle_de_la_caisse: bool


class Article(Event):
    source: str
    texte: str
    biais: str

class Consultation(Event):
    agent: str
    requete: str
    passages: list[str]
    scores: list[float]

class BilanRun(Event):
    effondrement: bool
    incidents: int
    incidents_rag: int
    duree: float
    retraits_cumules: float