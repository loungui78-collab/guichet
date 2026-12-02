import asyncio
import json
import sys
import threading
import time

from confluent_kafka import Consumer
from websockets.asyncio.server import serve, broadcast

# Utilisation :
#   python bridge.py live
#   python bridge.py replay monde_alarmiste 0
#   python bridge.py replay monde_alarmiste 0 4     (4 s réelles par jour simulé)
MODE = sys.argv[1] if len(sys.argv) > 1 else "live"
CONFIG = sys.argv[2] if len(sys.argv) > 2 else None
RUN = int(sys.argv[3]) if len(sys.argv) > 3 else 0
JOUR = float(sys.argv[4]) if len(sys.argv) > 4 else 1.0   # durée réelle d'un jour simulé (replay)
PAUSE_EVENEMENTS = 0.05                                   # pause entre deux événements (replay)

TOPICS = ["retraits", "etat_caisse", "decisions", "messages", "presse"]
clients = set()


def kafka_thread(loop, queue):
    c = Consumer({"bootstrap.servers": "localhost:9092",
                  "group.id": f"bridge{time.time()}",
                  "auto.offset.reset": "earliest" if MODE == "replay" else "latest"})
    c.subscribe(TOPICS)

    def envoyer(e):
        loop.call_soon_threadsafe(queue.put_nowait, json.dumps(e))

    if MODE == "live":
        while True:
            m = c.poll(1)
            if m is None or m.error():
                continue
            e = json.loads(m.value())
            e["topic"] = m.topic()
            envoyer(e)
    else:
        evts, vide = [], 0
        while vide < 3:
            m = c.poll(2)
            if m is None or m.error():
                vide += 1
                continue
            vide = 0
            e = json.loads(m.value())
            e["topic"] = m.topic()
            if e.get("config") == CONFIG and e.get("run_id") == RUN:
                evts.append(e)
        evts.sort(key=lambda e: e["ts_reel"])
        print(len(evts), "événements à rejouer, en attente de Godot...")
        while not clients:
            time.sleep(0.5)
        time.sleep(2)
        t_prev = None
        for e in evts:
            if e["temps_sim"] != t_prev:
                time.sleep(JOUR)
                t_prev = e["temps_sim"]
            envoyer(e)
            time.sleep(PAUSE_EVENEMENTS)
        print("rejeu terminé")


async def handler(ws):
    clients.add(ws)
    try:
        await ws.wait_closed()
    finally:
        clients.discard(ws)


async def main():
    if MODE == "replay" and CONFIG is None:
        print("Utilisation : python bridge.py replay <config> <run>   ex. replay monde_alarmiste 0")
        return
    loop = asyncio.get_running_loop()
    queue = asyncio.Queue()
    threading.Thread(target=kafka_thread, args=(loop, queue), daemon=True).start()
    async with serve(handler, "localhost", 8765):
        print("Pont prêt sur ws://localhost:8765, mode", MODE)
        while True:
            broadcast(clients, await queue.get())


asyncio.run(main())
