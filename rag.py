"""RAG minimal : recherche des passages les plus proches par embeddings (Ollama) et similarité cosinus.

Le corpus étant petit (quelques dizaines de passages), aucune base vectorielle n'est nécessaire :
les vecteurs sont calculés une fois puis gardés dans un fichier cache (rag_index.json).
"""
import hashlib
import json
import math
import os

import ollama

from corpus import PASSAGES

MODELE_EMBEDDING = "nomic-embed-text"
CACHE = "rag_index.json"


def cosinus(a, b):
    produit = sum(x * y for x, y in zip(a, b))
    norme = math.sqrt(sum(x * x for x in a)) * math.sqrt(sum(y * y for y in b))
    return produit / norme if norme else 0.0


class Retriever:
    def __init__(self, passages=None, modele=MODELE_EMBEDDING, cache=CACHE):
        self.passages = PASSAGES if passages is None else passages
        self.modele = modele
        self.cache = cache
        self.vecteurs = self._charger_ou_calculer()

    def _empreinte(self):
        contenu = self.modele + json.dumps(self.passages, ensure_ascii=False, sort_keys=True)
        return hashlib.sha256(contenu.encode("utf-8")).hexdigest()

    def _charger_ou_calculer(self):
        empreinte = self._empreinte()
        if os.path.exists(self.cache):
            with open(self.cache, encoding="utf-8") as f:
                index = json.load(f)
            if index.get("empreinte") == empreinte:
                return index["vecteurs"]
        vecteurs = self._embed([p["texte"] for p in self.passages])
        with open(self.cache, "w", encoding="utf-8") as f:
            json.dump({"empreinte": empreinte, "vecteurs": vecteurs}, f)
        return vecteurs

    def _embed(self, textes):
        reponse = ollama.embed(model=self.modele, input=textes)
        return [list(v) for v in reponse["embeddings"]]

    def chercher(self, requete, k=2):
        """Retourne les k passages les plus proches : liste de (score, passage), meilleur en premier."""
        q = self._embed([requete])[0]
        classement = [(cosinus(q, v), p) for v, p in zip(self.vecteurs, self.passages)]
        classement.sort(key=lambda x: -x[0])
        return classement[:k]
