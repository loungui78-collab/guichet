import random
import time
from confluent_kafka import Producer
from caisse import Caisse
from events import Retrait, EtatCaisse, BilanRun

N_AGENTS = 20
DEPOT = 10_000
TAUX_RESERVE = 0.25
T_MAX = 15
T_RUMEUR = 3
P_RUMEUR = 0.15
N_RUNS = 5
AGENCES = ["bourg", "marche", "zone_artisanale"]

p = Producer({"bootstrap.servers": "localhost:9092"})


def publier(topic, evt):
    p.produce(topic, evt.model_dump_json().encode())


class DeposantRegles:
    def __init__(self, idx, agence, rng):
        self.idx, self.agence = idx, agence
        self.nom = f"d{idx}"
        self.depot = DEPOT
        self.rumeur = False
        self.seuil = rng.uniform(0.10, 0.40)

    def decider(self, t, taux_panique):
        if self.depot <= 0:
            return 0
        return self.depot if (self.rumeur or taux_panique > self.seuil) else 0


def executer(config, fabrique, n_runs=N_RUNS, hook=None):
    bilan = []
    for run in range(n_runs):
        debut = time.time()
        rng_ag = random.Random(100 + run)
        rng_seuils = random.Random(1000 + run)
        rng_ordre = random.Random(2000 + run)
        rng_rum = random.Random(3000 + run)

        caisse = Caisse(depots_total=N_AGENTS * DEPOT, taux_reserve=TAUX_RESERVE)
        agents = []
        for i in range(N_AGENTS):
            a = fabrique(i, rng_ag.choice(AGENCES), rng_seuils)
            a.run, a.config = run, config
            agents.append(a)
        entendent = {i for i in range(N_AGENTS) if rng_rum.random() < P_RUMEUR}

        taux_panique = 0.0
        t_eff = None
        for t in range(T_MAX):
            if t == T_RUMEUR:
                for a in agents:
                    a.rumeur = a.idx in entendent
            if hook:
                hook(t, agents, run, config)
            nb_retraits = 0
            ordre = agents[:]
            rng_ordre.shuffle(ordre)
            for a in ordre:
                if caisse.effondree:
                    break
                montant = a.decider(t, taux_panique)
                if montant:
                    verse = caisse.retirer(montant)
                    a.depot -= verse
                    nb_retraits += 1
                    publier("retraits", Retrait(temps_sim=t, run_id=run, config=config,
                                                agent=a.nom, agence=a.agence, montant=verse))
            taux_panique = nb_retraits / N_AGENTS
            publier("etat_caisse", EtatCaisse(temps_sim=t, run_id=run, config=config,
                                              reserves=caisse.reserves,
                                              retraits_cumules=caisse.retraits_cumules))
            if caisse.effondree:
                t_eff = t
                break

        incidents = sum(getattr(a, "incidents", 0) for a in agents)
        incidents_rag = sum(getattr(a, "incidents_rag", 0) for a in agents)
        duree = time.time() - debut
        etat = f"effondrement a t={t_eff}" if t_eff is not None else "tient"
        print(f"[{config}] run {run}: {etat} | retraits cumules={caisse.retraits_cumules:.0f} "
              f"| incidents={incidents} | {duree:.0f}s")
        publier("bilans", BilanRun(temps_sim=t_eff if t_eff is not None else T_MAX - 1,
                                   run_id=run, config=config,
                                   effondrement=t_eff is not None,
                                   incidents=incidents, incidents_rag=incidents_rag,
                                   duree=duree, retraits_cumules=caisse.retraits_cumules))
        bilan.append(t_eff)

    p.flush()
    nb = sum(1 for x in bilan if x is not None)
    print(f"[{config}] BILAN : {nb}/{n_runs} runs avec effondrement")
    return bilan


if __name__ == "__main__":
    executer("regles", lambda i, ag, rng: DeposantRegles(i, ag, rng))