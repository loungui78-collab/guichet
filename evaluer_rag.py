"""Évaluation de la qualité de la recherche (exigence F2) : le bon passage est-il retrouvé ?

Usage : python evaluer_rag.py
Prérequis : ollama pull nomic-embed-text
"""
from rag import Retriever

# (question, identifiants de passages acceptables)
QUESTIONS = [
    ("Quelle part des dépôts la Caisse garde-t-elle en réserve ?", {"R1", "R3"}),
    ("Mes dépôts sont-ils protégés si la Caisse ferme ?", {"G1"}),
    ("Que s'est-il passé la dernière fois qu'une banque locale a fait faillite ?", {"H1"}),
    ("Le Journal du Bourg est-il fiable ?", {"P1"}),
    ("Peut-on croire les rumeurs des réseaux sociaux ?", {"S1"}),
    ("Qui dirige la Caisse ?", {"D1"}),
    ("Pourquoi Radio Marché parle-t-elle bien de la Caisse ?", {"P2"}),
    ("Que se passe-t-il quand les réserves sont épuisées ?", {"F1"}),
    ("Qui retire son argent en premier en cas de panique ?", {"E1"}),
    ("La Caisse a-t-elle prêté beaucoup à un promoteur ?", {"R2"}),
    ("La Caisse peut-elle faire face à un retrait massif de ses clients ?", {"E2"}),
]


def evaluer(retriever, questions=QUESTIONS, k=3):
    """Retourne rappel@1, rappel@k et rang réciproque moyen (MRR), plus le détail par question."""
    rappel1 = rappelk = mrr = 0.0
    detail = []
    for question, attendus in questions:
        ids = [p["id"] for _, p in retriever.chercher(question, k)]
        rang = next((i + 1 for i, x in enumerate(ids) if x in attendus), None)
        if rang == 1:
            rappel1 += 1
        if rang is not None:
            rappelk += 1
            mrr += 1.0 / rang
        detail.append((question, ids, rang))
    n = len(questions)
    return {"rappel@1": rappel1 / n, f"rappel@{k}": rappelk / n, "mrr": mrr / n, "detail": detail}


if __name__ == "__main__":
    resultat = evaluer(Retriever())
    for question, ids, rang in resultat["detail"]:
        print(("OK " if rang == 1 else "~  " if rang else "KO "), question, "->", ids)
    print({c: round(v, 2) for c, v in resultat.items() if c != "detail"})
