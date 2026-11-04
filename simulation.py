import json, random
from confluent_kafka import Producer
from caisse import Caisse
from events import Retrait, EtatCaisse

random.seed(42)
p = Producer({"bootstrap.servers": "localhost:9092"})

def publier(topic, evt):
    p.produce(topic, evt.model_dump_json().encode())

class DeposantRegles:
    def __init__(self, nom, agence, depot):
        self.nom, self.agence, self.depot = nom, agence, depot
        self.seuil = random.uniform(0.03, 0.40)  # sensibilité à la panique

    def decider(self, taux_panique, rumeur):
        if self.depot <= 0:
            return 0
        if rumeur or taux_panique > self.seuil:
            return self.depot
        return 0

caisse = Caisse()
agences = ["bourg", "marche", "zone_artisanale"]
agents = [DeposantRegles(f"d{i}", random.choice(agences), 10_000) for i in range(100)]

taux_panique = 0.0
for t in range(30):
    rumeur = (t == 5)  # choc initial : une rumeur à t=5
    nb_retraits = 0
    for a in random.sample(agents, len(agents)):
        # à la rumeur, seuls 5 % des agents réagissent
        r = rumeur and random.random() < 0.05
        montant = a.decider(taux_panique, r)
        if montant and not caisse.effondree:
            verse = caisse.retirer(montant)
            a.depot -= verse
            nb_retraits += 1
            publier("retraits", Retrait(temps_sim=t, agent=a.nom, agence=a.agence, montant=verse))
    taux_panique = nb_retraits / len(agents)
    publier("etat_caisse", EtatCaisse(temps_sim=t, reserves=caisse.reserves,
                                      retraits_cumules=caisse.retraits_cumules))
    print(f"t={t:2d} retraits={nb_retraits:3d} reserves={caisse.reserves:10.0f}")
    if caisse.effondree:
        print("Caisse effondrée"); break

p.flush()