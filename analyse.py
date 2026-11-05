import json, time
from collections import Counter, defaultdict
from confluent_kafka import Consumer

c = Consumer({"bootstrap.servers": "localhost:9092",
              "group.id": f"analyse{time.time()}",
              "auto.offset.reset": "earliest"})
c.subscribe(["decisions"])
d, vide = [], 0
while vide < 3:
    m = c.poll(2)
    if m is None or m.error():
        vide += 1
        continue
    vide = 0
    e = json.loads(m.value())
    if e.get("config") == "llm_v2":
        d.append(e)
c.close()

n = max(len(d), 1)
print(len(d), "décisions", Counter(e["action"] for e in d))
print("croyance moyenne", sum(e["croyance_chute"] for e in d) / n)
print("anticipation moyenne", sum(e["anticipation_autres"] for e in d) / n)

par_profil = defaultdict(Counter)
for e in d:
    par_profil[int(e["agent"][3:]) % 4][e["action"]] += 1
print("par profil (0=boulangère, 1=retraité, 2=entrepreneur, 3=commerçant):", dict(par_profil))
print("incohérentes (croyance>=0.8 mais garder):",
      sum(1 for e in d if e["croyance_chute"] >= 0.8 and e["action"] == "garder"), "/", len(d))

for e in sorted(d, key=lambda e: -e["croyance_chute"])[:5]:
    print(e["croyance_chute"], e["action"], "|", e["justification"])