import json
import ollama

from events import DecisionLLM
from memoire import Memoire
from simulation import publier, executer, DEPOT

MODELE = "llama3.2:3b"
CONFIG = "llm_v2_pg"
MEM = Memoire()

PROFILS = [
    "boulangère dont toute la trésorerie est à la Caisse et qui doit payer ses fournisseurs vendredi",
    "retraité fidèle à la Caisse depuis 40 ans, confiant mais facilement anxieux",
    "jeune entrepreneur connecté qui lit les réseaux sociaux et réagit vite",
    "commerçant prudent qui garde toujours une partie de ses économies chez lui",
]


class DeposantLLM:
    # rng est accepté pour être compatible avec la fabrique de simulation.py.
    def __init__(self, idx, agence, rng=None):
        self.idx = idx
        self.agence = agence
        self.nom = f"llm{idx}"
        self.profil = PROFILS[idx % len(PROFILS)]
        self.depot = DEPOT
        self.rumeur = False
        self.a_memoire = False
        self.incidents = 0

    def decider(self, t, taux_panique):
        if self.depot <= 0:
            return 0

        # Aucun appel au modèle tant que l'agent n'a aucune information nouvelle.
        if not self.rumeur and taux_panique == 0 and not self.a_memoire:
            return 0

        obs = f"Jour {t}. "
        if self.rumeur:
            obs += (
                "Tu as entendu dire que la Caisse a prêté une grosse somme "
                "à un client en difficulté. "
            )
        obs += (
            f"Hier, {round(taux_panique * 100)} % des déposants "
            "ont retiré leur argent."
        )

        try:
            MEM.ajouter(
                self.config, self.run, self.nom, t, "observation", obs
            )
            self.a_memoire = True
            souvenirs = MEM.derniers(self.config, self.run, self.nom)

            system = (
                f"Tu es un {self.profil}. Tu as ton épargne déposée à la Caisse. "
                "Si la Caisse s'effondre, ceux qui n'ont pas retiré leur argent "
                "à temps le perdent ; ceux qui retirent en premier sont payés "
                "en totalité. Retirer te met à l'abri mais peut contribuer à "
                "la panique ; garder te fait courir le risque de tout perdre "
                "si la Caisse tombe. Décide de ce qui protège le mieux ton épargne. "
                "Réponds uniquement en JSON avec ces clés : "
                '{"croyance_chute": nombre entre 0 et 1, '
                '"anticipation_autres": nombre entre 0 et 1, '
                '"justification": "une phrase", '
                '"action": "retirer" ou "garder"}'
            )

            rep = ollama.chat(
                model=MODELE,
                format="json",
                options={"temperature": 0.8, "num_predict": 150},
                messages=[
                    {"role": "system", "content": system},
                    {"role": "user", "content": "\n".join(souvenirs)},
                ],
            )

            decision = json.loads(rep["message"]["content"])
            action = decision["action"]

            if action not in ("retirer", "garder"):
                raise ValueError(f"Action LLM invalide : {action}")

            croyance = float(decision["croyance_chute"])
            anticipation = float(decision["anticipation_autres"])
            if not 0 <= croyance <= 1 or not 0 <= anticipation <= 1:
                raise ValueError("Les probabilités doivent être comprises entre 0 et 1.")

            justification = str(decision.get("justification", ""))

            publier(
                "decisions",
                DecisionLLM(
                    temps_sim=t,
                    run_id=self.run,
                    config=self.config,
                    agent=self.nom,
                    croyance_chute=croyance,
                    anticipation_autres=anticipation,
                    action=action,
                    justification=justification,
                ),
            )

            MEM.ajouter(
                self.config,
                self.run,
                self.nom,
                t,
                "decision",
                f"{action} | {justification}",
            )

            # Le montant retourné est ensuite réellement débité par executer().
            return self.depot if action == "retirer" else 0

        except Exception as exc:
            self.incidents += 1
            print(
                f"[ERREUR LLM] agent={self.nom}, jour={t}, "
                f"incident={self.incidents}: {type(exc).__name__}: {exc}"
            )
            return 0


if __name__ == "__main__":
    MEM.effacer(CONFIG)
    executer(CONFIG, lambda i, ag, rng: DeposantLLM(i, ag, rng))
