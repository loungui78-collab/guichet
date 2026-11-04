import json
from confluent_kafka import Producer, Consumer

TOPIC = "retraits"

p = Producer({"bootstrap.servers": "localhost:9092"})
event = {"agent": "boulangere", "montant": 500, "temps_sim": 1}
p.produce(TOPIC, json.dumps(event).encode())
p.flush()

c = Consumer({
    "bootstrap.servers": "localhost:9092",
    "group.id": "test",
    "auto.offset.reset": "earliest",
})
c.subscribe([TOPIC])
msg = c.poll(10)
print(json.loads(msg.value()) if msg and not msg.error() else msg.error() if msg else "rien reçu")
c.close()
