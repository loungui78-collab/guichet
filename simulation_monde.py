import json
import random
import sys
import ollama
from events import DecisionLLM, Message, Article
from memoire import Memoire
from simulation import publier, executer, DEPOT

MODELE = "llama3.2:3b"
SCENARIO = sys.argv[1] if len(sys.argv) > 1 else "alarmiste"
CONFIG = f"monde_{SCENARIO}"
N_RUNS_MONDE = 3
P_CONV = 0.35
MEM = Memoire()

PRENOMS = ["Fatima", "Youssef", "Khadija", "Omar", "Aïcha", "Hassan", "Samira", "Mehdi",
           "Nadia", "Karim", "Laila", "Rachid", "Salma", "Amine", "Houda", "Saïd",
           "Imane", "Driss", "Zineb", "Anas"]

PROFILS = [
    "boulangère dont toute la trésorerie est à la Caisse et qui doit payer ses fournisseurs vendredi",
    "retraité fidèle à la Caisse depuis 40 ans, confiant mais facilement anxieux",
    "jeune entrepreneur connecté qui lit les réseaux sociaux et réagit vite",
    "commerçant prudent qui garde toujours une partie de ses économies chez lui",
]
PROFIL_COURT = ["boulangère", "retraité", "entrepreneur", "commerçant"]

RUMEUR_SOCIALE = ("Réseaux sociaux",
                  "Plusieurs clients racontent que la Caisse aurait tardé à rembourser un gros dépôt. "
                  "Ça circule beaucoup ce matin.", "rumeur")

PRESSE = {
    "alarmiste": {
        3: RUMEUR_SOCIALE,
        5: ("Le Journal du Bourg",
            "EXCLUSIF : la Caisse aurait prêté une fortune à un promoteur en faillite. "
            "Des sources internes parlent de réserves « au plus bas ».", "alarmiste"),
    },
    "rassurant": {
        3: RUMEUR_SOCIALE,
        5: ("Radio Marché",
            "Le directeur de la Caisse dément toute difficulté : « Les réserves sont solides "
            "et vos dépôts sont garantis. »", "rassurant"),
    },
    "sans_presse": {},
}

# probabilité de lire chaque source selon le profil (boulangère, retraité, entrepreneur, commerçant)
EXPOSITION = {
    "Réseaux sociaux": [0.3, 0.1, 0.9, 0.4],
    "Le Journal du Bourg": [0.5, 0.7, 0.3, 0.6],
    "Radio Marché": [0.7, 0.8, 0.3, 0.5],
}


def souvenirs(config, run, agent, k=5):
    lignes = MEM.conn.execute(
        "SELECT contenu FROM memoire_agent WHERE config = %s AND run_id = %s AND agent = %s "
        "AND type <> 'decision' ORDER BY id DESC LIMIT %s",
        (config, run, agent, k)).fetchall()
    return [l[0] for l in reversed(lignes)]


class DeposantMonde:
    def __init__(self, idx, agence):
        self.idx, self.agence = idx, agence
        self.nom = f"llm{idx}"
        self.prenom = PRENOMS[idx % len(PRENOMS)]
        self.k = idx % 4
        self.profil = PROFILS[self.k]
        self.depot = DEPOT
        self.rumeur = False
        self.rumeur_notee = False
        self.info = False
        self.voisins = []
        self.incidents = 0

    def noter(self, t, type_, texte):
        MEM.ajouter(self.config, self.run, self.nom, t, type_, texte)

    def recevoir_presse(self, t, source, texte):
        self.noter(t, "presse", f"[{source}] {texte}")
        self.info = True

    def recevoir_message(self, t, de, texte, parle_caisse):
        self.noter(t, "conversation", f"{de.prenom} t'a dit : « {texte} »")
        if parle_caisse:
            self.info = True

    def parler(self, t, voisin):
        sv = souvenirs(self.config, self.run, self.nom)
        contexte = "\n".join(sv) if sv else "Rien de particulier aujourd'hui."
        system = (
            f"Tu es {self.prenom}, {self.profil}. Tu croises {voisin.prenom}, ton voisin "
            f"({PROFIL_COURT[voisin.k]}). Dis-lui une ou deux phrases courtes, comme dans la vraie vie : "
            "salutation, nouvelles, et si on t'a parlé, réponds. "
            "Si tu as entendu parler de la Caisse (rumeur, journal, radio, voisin), tu peux en parler "
            "à ta façon : tu peux exagérer, minimiser ou déformer ce que tu as entendu, comme font les gens. "
            "Si tu n'as rien entendu sur la Caisse, n'en parle pas. "
            'Réponds uniquement en JSON : {"texte": "ce que tu dis", "parle_de_la_caisse": true ou false}')
        try:
            rep = ollama.chat(
                model=MODELE, format="json",
                options={"temperature": 0.9, "num_predict": 100},
                messages=[{"role": "system", "content": system},
                          {"role": "user", "content": "Ce que tu sais :\n" + contexte}])
            d = json.loads(rep["message"]["content"])
            pc = d["parle_de_la_caisse"]
            if not isinstance(pc, bool):
                pc = str(pc).lower() == "true"
            return str(d["texte"]), pc
        except Exception:
            self.incidents += 1
            return None

    def decider(self, t, taux_panique):
        if self.depot <= 0:
            return 0
        if not (self.info or self.rumeur or taux_panique > 0):
            return 0
        self.info = True
        obs = f"Jour {t}. "
        if self.rumeur and not self.rumeur_notee:
            obs += "On t'a murmuré que la Caisse a prêté une grosse somme à un client en difficulté. "
            self.rumeur_notee = True
        obs += f"Hier, {round(taux_panique * 100)} % des déposants ont retiré leur argent."
        self.noter(t, "observation", obs)
        system = (
            f"Tu es {self.prenom}, {self.profil}. Tu as ton épargne déposée à la Caisse. "
            "Si la Caisse s'effondre, ceux qui n'ont pas retiré leur argent à temps le perdent ; "
            "ceux qui retirent en premier sont payés en totalité. "
            "Retirer te met à l'abri mais peut contribuer à la panique ; "
            "garder te fait courir le risque de tout perdre si la Caisse tombe. "
            "Tu te fais ton avis à partir de ce que tu entends (voisins, journal, radio, réseaux sociaux) "
            "et de ce que tu observes. Ces sources ne sont pas toujours fiables ni objectives : "
            "certaines exagèrent, d'autres minimisent, et tu leur fais plus ou moins confiance selon ton caractère. "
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
                          {"role": "user", "content": "\n".join(souvenirs(self.config, self.run, self.nom, 6))}])
            d = json.loads(rep["message"]["content"])
            if d["action"] not in ("retirer", "garder"):
                raise ValueError("action invalide")
            publier("decisions", DecisionLLM(
                temps_sim=t, run_id=self.run, config=self.config, agent=self.nom,
                croyance_chute=float(d["croyance_chute"]),
                anticipation_autres=float(d["anticipation_autres"]),
                action=d["action"], justification=str(d["justification"])))
            MEM.ajouter(self.config, self.run, self.nom, t, "decision",
                        f"{d['action']} | {d['justification']}")
            return self.depot if d["action"] == "retirer" else 0
        except Exception:
            self.incidents += 1
            return 0


RNGS = {}


def hook(t, agents, run, config):
    """Appelé au début de chaque pas : presse, réseaux sociaux et conversations entre voisins."""
    rng = RNGS.setdefault(run, random.Random(4000 + run))
    if t == 0:
        n = len(agents)
        for a in agents:
            proches = {(a.idx + 1) % n, (a.idx - 1) % n}
            autres = [j for j in range(n) if j != a.idx and j not in proches]
            a.voisins = sorted(proches) + [rng.choice(autres)]
    art = PRESSE[SCENARIO].get(t)
    if art:
        source, texte, biais = art
        publier("presse", Article(temps_sim=t, run_id=run, config=config,
                                  source=source, texte=texte, biais=biais))
        for a in agents:
            if a.depot > 0 and rng.random() < EXPOSITION[source][a.k]:
                a.recevoir_presse(t, source, texte)
    for a in agents:
        if a.depot <= 0 or rng.random() > P_CONV:
            continue
        b = agents[rng.choice(a.voisins)]
        if b.depot <= 0:
            continue
        r = a.parler(t, b)
        if r is None:
            continue
        texte, pc = r
        publier("messages", Message(temps_sim=t, run_id=run, config=config, emetteur=a.nom,
                                    destinataire=b.nom, texte=texte, parle_de_la_caisse=pc))
        b.recevoir_message(t, a, texte, pc)


if __name__ == "__main__":
    MEM.effacer(CONFIG)
    executer(CONFIG, lambda i, ag, rng: DeposantMonde(i, ag), n_runs=N_RUNS_MONDE, hook=hook)