import time
from pydantic import BaseModel, Field

SCHEMA_VERSION = 1

class Event(BaseModel):
    schema_version: int = SCHEMA_VERSION
    temps_sim: int                                  # pas de simulation
    ts_reel: float = Field(default_factory=time.time)  # heure de traitement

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