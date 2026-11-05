import json
import ollama
from events import DecisionLLM
from simulation import publier, executer, DEPOT

MODELE = "llama3.2:3b"

PROFILS = [
    "boulangère dont toute la trésorerie est à la Caisse et qui doit payer ses fournisseurs vendredi",
    "retraité fidèle à la Caisse depuis 40 ans, confiant mais facilement anxieux",
    "jeune entrepreneur connecté qui lit les réseaux sociaux et réagit vite",
    "commerçant prudent qui garde toujours une partie de ses économies chez lui",
]


class DeposantLLM:
    def __init__(self, idx, agence):
        self.idx, self.agence = idx, agence
        self.nom = f"llm{idx}"
        self.profil = PROFILS[idx % len(PROFILS)]
        self.depot = DEPOT
        self.rumeur = False
        self.memoire = []
        self.incidents = 0

    def decider(self, t, taux_panique):
        if self.depot <= 0:
            return 0
        if not self.rumeur and taux_panique == 0 and not self.memoire:
            return 0  # rien à signaler : pas d'appel au modèle
        obs = f"Jour {t}. "
        if self.rumeur:
            obs += "Tu as entendu dire que la Caisse a prêté une grosse somme à un client en difficulté. "
        obs += f"Hier, {round(taux_panique * 100)} % des déposants ont retiré leur argent."
        self.memoire = (self.memoire + [obs])[-3:]
        system = (
            f"Tu es un {self.profil}. Tu as ton épargne déposée à la Caisse. "
            "Si la Caisse s'effondre, ceux qui n'ont pas retiré leur argent à temps le perdent ; "
            "ceux qui retirent en premier sont payés en totalité. "
            "Retirer te met à l'abri mais peut contribuer à la panique ; "
            "garder te fait courir le risque de tout perdre si la Caisse tombe. "
            "Décide de ce qui protège le mieux ton épargne. "
            "Réponds uniquement en JSON, avec les clés dans cet ordre : "
            '{"croyance_chute": nombre entre 0 et 1, '
            '"anticipation_autres": nombre entre 0 et 1 (part des déposants prêts à retirer), '
            '"justification": "une phrase", "action": "retirer" ou "garder"}')
        try:
            rep = ollama.chat(
                model=MODELE, format="json",
                options={"temperature": 0.8, "num_predict": 150},
                messages=[{"role": "system", "content": system},
                          {"role": "user", "content": "\n".join(self.memoire)}])
            d = json.loads(rep["message"]["content"])
            if d["action"] not in ("retirer", "garder"):
                raise ValueError("action invalide")
            publier("decisions", DecisionLLM(
                temps_sim=t, run_id=self.run, config=self.config, agent=self.nom,
                croyance_chute=float(d["croyance_chute"]),
                anticipation_autres=float(d["anticipation_autres"]),
                action=d["action"], justification=str(d["justification"])))
            return self.depot if d["action"] == "retirer" else 0
        except Exception:
            self.incidents += 1
            return 0


if __name__ == "__main__":
    executer("llm_v2", lambda i, ag, rng: DeposantLLM(i, ag))