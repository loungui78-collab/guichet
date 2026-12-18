"""RAG sur PostgreSQL + pgvector : les documents du monde vivent dans la base de données.

- Table `rag_passages` : id, source, fiabilite, texte, empreinte, embedding vector(768).
- `corpus.py` ne sert qu'à amorcer la table : un passage absent de la base y est inséré,
  mais la base reste la référence (rien n'est écrasé ni supprimé).
- Un passage sans vecteur, ou dont le texte a changé, reçoit son embedding (Ollama,
  nomic-embed-text) au démarrage. Ajouter un document = un simple INSERT SQL.
- La recherche utilise la distance cosinus de pgvector (opérateur <=>) avec un index HNSW.
"""
import hashlib
import os

import ollama
import psycopg

from corpus import PASSAGES

MODELE_EMBEDDING = "nomic-embed-text"
DIMENSION = 768
TABLE = "rag_passages"
DSN = os.environ.get(
    "GUICHET_DSN",
    "host=localhost port=5433 dbname=guichet user=postgres password=guichet "
    "sslmode=disable gssencmode=disable")


def vecteur_texte(vecteur):
    """Format texte accepté par pgvector : [0.1,0.2,...]"""
    return "[" + ",".join(f"{x:.8f}" for x in vecteur) + "]"


class Retriever:
    def __init__(self, passages=None, modele=MODELE_EMBEDDING, dsn=DSN):
        self.passages = PASSAGES if passages is None else passages
        self.modele = modele
        self.conn = psycopg.connect(dsn, autocommit=True)
        self.conn.execute("CREATE EXTENSION IF NOT EXISTS vector")
        self.conn.execute(
            f"CREATE TABLE IF NOT EXISTS {TABLE} ("
            "id TEXT PRIMARY KEY, source TEXT, fiabilite TEXT, texte TEXT, "
            f"empreinte TEXT, embedding vector({DIMENSION}))")
        self.conn.execute(
            f"CREATE INDEX IF NOT EXISTS {TABLE}_hnsw ON {TABLE} "
            "USING hnsw (embedding vector_cosine_ops)")
        self._amorcer()
        self._calculer_les_vecteurs_manquants()

    def _empreinte(self, texte):
        return hashlib.sha256((self.modele + "|" + texte).encode("utf-8")).hexdigest()

    def _embed(self, textes):
        reponse = ollama.embed(model=self.modele, input=textes)
        vecteurs = [list(v) for v in reponse["embeddings"]]
        for v in vecteurs:
            if len(v) != DIMENSION:
                raise ValueError(f"embedding de dimension {len(v)}, {DIMENSION} attendu")
        return vecteurs

    def _amorcer(self):
        """Insère les passages de corpus.py absents de la base, sans toucher aux autres."""
        for p in self.passages:
            self.conn.execute(
                f"INSERT INTO {TABLE} (id, source, fiabilite, texte) VALUES (%s, %s, %s, %s) "
                "ON CONFLICT (id) DO NOTHING",
                (p["id"], p["source"], p["fiabilite"], p["texte"]))

    def _calculer_les_vecteurs_manquants(self):
        """Calcule l'embedding des passages sans vecteur ou dont le texte a changé."""
        lignes = self.conn.execute(f"SELECT id, texte, empreinte FROM {TABLE}").fetchall()
        a_faire = [(i, t) for i, t, e in lignes if e != self._empreinte(t)]
        if not a_faire:
            return
        vecteurs = self._embed([t for _, t in a_faire])
        for (i, t), v in zip(a_faire, vecteurs):
            self.conn.execute(
                f"UPDATE {TABLE} SET empreinte = %s, embedding = %s::vector WHERE id = %s",
                (self._empreinte(t), vecteur_texte(v), i))

    def chercher(self, requete, k=2):
        """Retourne les k passages les plus proches : liste de (score, passage), meilleur en premier."""
        q = vecteur_texte(self._embed([requete])[0])
        lignes = self.conn.execute(
            f"SELECT id, source, fiabilite, texte, 1 - (embedding <=> %s::vector) "
            f"FROM {TABLE} WHERE embedding IS NOT NULL "
            f"ORDER BY embedding <=> %s::vector LIMIT %s",
            (q, q, k)).fetchall()
        return [(float(score), {"id": i, "source": s, "fiabilite": f, "texte": t})
                for i, s, f, t, score in lignes]

    def fermer(self):
        self.conn.close()
