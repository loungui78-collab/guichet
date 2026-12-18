"""Tableau de bord GUICHET : relit les événements Kafka d'un scénario et produit une page web.

Utilisation :
    python dashboard.py                    # scénario « alarmiste »
    python dashboard.py rassurant
    python dashboard.py monde_sans_presse --sans-ouvrir

Depuis un autre script (par exemple à la fin de simulation_monde.py) :
    import dashboard
    dashboard.generer("alarmiste")

La page est autonome (graphiques en SVG, aucune bibliothèque externe) et s'ouvre dans le navigateur.
Elle peut être générée pendant qu'une simulation tourne : les runs non terminés sont marqués « en cours ».
"""
import argparse
import html
import json
import math
import re
import statistics
import sys
import time
import webbrowser
from collections import Counter, defaultdict
from datetime import datetime
from pathlib import Path

BOOTSTRAP = "localhost:9092"
TOPICS = ["retraits", "etat_caisse", "decisions", "messages", "presse", "consultations", "bilans"]
PROFILS = ["boulangère", "retraité", "entrepreneur", "commerçant"]   # idx % 4, comme simulation_monde.py
T_MAX = 15            # nombre de jours simulés (T_MAX de simulation.py)
SEUIL_HAUT = 0.6      # croyance de chute « élevée » : si l'agent garde quand même, décision incohérente
SEUIL_BAS = 0.3       # croyance de chute « faible » : si l'agent retire quand même, décision incohérente
COULEURS = ["#e4572e", "#2e86ab", "#59a14f", "#f2a900", "#8e5ea2", "#17a398", "#b07aa1", "#7f7f7f"]

try:
    from corpus import PASSAGES
    CORPUS = {p["id"]: p for p in PASSAGES}
except Exception:
    CORPUS = {}

esc = html.escape


# ------------------------------------------------------------------ lecture Kafka

def lire_kafka(bootstrap=BOOTSTRAP):
    """Relit tous les événements des topics du projet, du début jusqu'à la fin actuelle."""
    from confluent_kafka import Consumer, TopicPartition
    c = Consumer({"bootstrap.servers": bootstrap, "group.id": f"dashboard{time.time()}",
                  "enable.auto.commit": False, "auto.offset.reset": "earliest"})
    try:
        md = c.list_topics(timeout=10)
        fin, parts = {}, []
        for t in TOPICS:
            info = md.topics.get(t)
            if info is None or info.error is not None:
                continue
            for p in info.partitions:
                bas, haut = c.get_watermark_offsets(TopicPartition(t, p), timeout=10)
                if haut > bas:
                    fin[(t, p)] = haut
                    parts.append(TopicPartition(t, p, bas))
        evts = []
        if not parts:
            return evts
        c.assign(parts)
        restants = set(fin)
        vides = erreurs = 0
        while restants and vides < 10 and erreurs < 50:
            m = c.poll(1.0)
            if m is None:
                vides += 1
                continue
            if m.error():
                erreurs += 1
                continue
            vides = 0
            try:
                e = json.loads(m.value())
            except ValueError:
                continue
            e["topic"] = m.topic()
            evts.append(e)
            if m.offset() >= fin[(m.topic(), m.partition())] - 1:
                restants.discard((m.topic(), m.partition()))
        return evts
    finally:
        c.close()


def derniere_execution(evts):
    """Kafka garde tout : si un même (config, run) a été exécuté plusieurs fois, on garde la dernière.
    Une nouvelle exécution se reconnaît à un retour en arrière du temps simulé."""
    evts = sorted(evts, key=lambda e: e["ts_reel"])
    debut, t_prev = 0, -1
    for i, e in enumerate(evts):
        if e["temps_sim"] < t_prev:
            debut = i
        t_prev = e["temps_sim"]
    return evts[debut:]


# ------------------------------------------------------------------ analyse

def moy(valeurs):
    v = [x for x in valeurs if x is not None]
    return sum(v) / len(v) if v else None


def ecart(valeurs):
    return statistics.pstdev(valeurs) if len(valeurs) > 1 else 0.0


def profil_de(agent):
    m = re.search(r"(\d+)$", agent)
    if not agent.startswith("llm") or not m:
        return None
    return PROFILS[int(m.group(1)) % 4]


def analyser(config, run_id, evts):
    par = defaultdict(list)
    for e in evts:
        par[e["topic"]].append(e)
    t_max = max(e["temps_sim"] for e in evts)
    jours = list(range(t_max + 1))

    # caisse
    caisse = sorted(par["etat_caisse"], key=lambda e: (e["temps_sim"], e["ts_reel"]))
    par_jour_caisse = {e["temps_sim"]: e for e in caisse}
    initial = (caisse[0]["reserves"] + caisse[0]["retraits_cumules"]) if caisse else None
    reserves, dernier = [], None
    for t in jours:
        if t in par_jour_caisse:
            dernier = par_jour_caisse[t]["reserves"]
        reserves.append(dernier)
    reserves_pct = [None if (v is None or not initial) else 100.0 * v / initial for v in reserves]
    t_eff = next((e["temps_sim"] for e in caisse if e["reserves"] <= 0), None)
    retraits_cumules = caisse[-1]["retraits_cumules"] if caisse else 0.0
    bilan = par["bilans"][-1] if par["bilans"] else None
    complet = t_eff is not None or t_max >= T_MAX - 1 or bilan is not None
    statut = "effondrement" if t_eff is not None else ("tient" if complet else "en cours")

    # retraits
    retraits_n = [0] * len(jours)
    retraits_m = [0.0] * len(jours)
    prof_ret = Counter()
    for e in par["retraits"]:
        retraits_n[e["temps_sim"]] += 1
        retraits_m[e["temps_sim"]] += e["montant"]
        p = profil_de(e["agent"])
        if p:
            prof_ret[p] += 1

    # décisions : croyance, anticipation et leur dispersion entre agents
    dec_j = defaultdict(list)
    prof_dec, prof_dec_ret = Counter(), Counter()
    incoh_haute = incoh_basse = 0
    for e in par["decisions"]:
        dec_j[e["temps_sim"]].append(e)
        p = profil_de(e["agent"])
        if p:
            prof_dec[p] += 1
            if e["action"] == "retirer":
                prof_dec_ret[p] += 1
        if e["action"] == "garder" and e["croyance_chute"] >= SEUIL_HAUT:
            incoh_haute += 1
        if e["action"] == "retirer" and e["croyance_chute"] <= SEUIL_BAS:
            incoh_basse += 1
    cm, cb, ch, am, ab, ah, part_retire = [], [], [], [], [], [], []
    for t in jours:
        d = dec_j.get(t)
        if d:
            c = [x["croyance_chute"] for x in d]
            a = [x["anticipation_autres"] for x in d]
            mc, sc, ma, sa = moy(c), ecart(c), moy(a), ecart(a)
            cm.append(mc); cb.append(max(0.0, mc - sc)); ch.append(min(1.0, mc + sc))
            am.append(ma); ab.append(max(0.0, ma - sa)); ah.append(min(1.0, ma + sa))
            part_retire.append(100.0 * sum(1 for x in d if x["action"] == "retirer") / len(d))
        else:
            for l in (cm, cb, ch, am, ab, ah, part_retire):
                l.append(None)
    nb_dec = len(par["decisions"])
    pic = max((v for v in cm if v is not None), default=None)
    jour_pic = cm.index(pic) if pic is not None else None

    # social
    msgs_j = [0] * len(jours)
    msgs_caisse = 0
    for e in par["messages"]:
        msgs_j[e["temps_sim"]] += 1
        if e.get("parle_de_la_caisse"):
            msgs_caisse += 1
    articles = sorted((e["temps_sim"], e["source"], e["biais"]) for e in par["presse"])

    # RAG
    docs = Counter()
    scores = []
    for e in par["consultations"]:
        docs.update(e["passages"])
        scores.extend(e["scores"])

    # fiabilité
    ts = [e["ts_reel"] for e in evts]
    duree = bilan["duree"] if bilan else (max(ts) - min(ts))
    return {
        "config": config, "run": run_id, "jours": jours, "statut": statut, "t_eff": t_eff, "complet": complet,
        "t_max": t_max, "initial": initial, "reserves": reserves, "reserves_pct": reserves_pct,
        "retraits_cumules": retraits_cumules, "retraits_n": retraits_n, "retraits_m": retraits_m,
        "croy_moy": cm, "croy_bas": cb, "croy_haut": ch, "ant_moy": am, "ant_bas": ab, "ant_haut": ah,
        "part_retire": part_retire, "pic": pic, "jour_pic": jour_pic,
        "prof_ret": prof_ret, "prof_dec": prof_dec, "prof_dec_ret": prof_dec_ret,
        "msgs_j": msgs_j, "msgs_total": len(par["messages"]), "msgs_caisse": msgs_caisse, "articles": articles,
        "docs": docs, "score_moy": moy(scores), "nb_consult": len(par["consultations"]),
        "nb_dec": nb_dec, "incoh_haute": incoh_haute, "incoh_basse": incoh_basse,
        "incidents": bilan["incidents"] if bilan else None,
        "incidents_rag": bilan.get("incidents_rag") if bilan else None,
        "duree": duree, "duree_exacte": bilan is not None,
    }


def regrouper(evts):
    """{config: [analyse de chaque run]} en ne gardant que la dernière exécution de chaque run."""
    groupes = defaultdict(list)
    for e in evts:
        if e.get("config") is None:
            continue
        groupes[(e["config"], e.get("run_id", 0))].append(e)
    resultat = defaultdict(list)
    for (config, run_id), liste in groupes.items():
        liste = derniere_execution(liste)
        if liste:
            resultat[config].append(analyser(config, run_id, liste))
    for runs in resultat.values():
        runs.sort(key=lambda r: r["run"])
    return resultat


def agreger(runs):
    finis = [r for r in runs if r["complet"]]
    eff = [r["t_eff"] for r in finis if r["t_eff"] is not None]
    msgs = sum(r["msgs_total"] for r in runs)
    dec = sum(r["nb_dec"] for r in runs)
    return {
        "n": len(runs), "finis": len(finis), "effondres": len(eff),
        "jour_moy": moy(eff),
        "ret_moy": moy([r["retraits_cumules"] for r in finis]),
        "pic_moy": moy([r["pic"] for r in runs]),
        "part_caisse": (100.0 * sum(r["msgs_caisse"] for r in runs) / msgs) if msgs else None,
        "incoh": (100.0 * sum(r["incoh_haute"] + r["incoh_basse"] for r in runs) / dec) if dec else None,
        "duree": moy([r["duree"] for r in finis]),
    }


# ------------------------------------------------------------------ graphiques SVG

def _fmt(v, pct=False):
    if v is None:
        return "n/d"
    if pct:
        return f"{v:.0f} %"
    if isinstance(v, int):
        return f"{v:,}".replace(",", " ")
    if abs(v) >= 1000:
        return f"{v:,.0f}".replace(",", " ")
    return f"{v:.2f}".rstrip("0").rstrip(".")


def _joli_max(v):
    if v <= 0:
        return 1
    mag = 10 ** math.floor(math.log10(v))
    for m in (1, 2, 2.5, 5, 10):
        if v <= m * mag:
            return m * mag
    return 10 * mag


def graphique(xs, series, kind="ligne", ymin=0.0, ymax=None, w=520, h=250, unite=""):
    """series : liste de dict(nom, valeurs, couleur, [pointille], [bas, haut])."""
    L, R, T, B = 52, 12, 10, 32
    n = max(len(xs), 1)
    vals = [v for s in series for v in s["valeurs"] if v is not None]
    vals += [v for s in series for v in (s.get("haut") or []) if v is not None]
    if ymax is None:
        ymax = _joli_max(max(vals)) if vals else 1
    if ymax <= ymin:
        ymax = ymin + 1
    pw, ph = w - L - R, h - T - B

    def X(i):
        if kind == "barres":
            return L + pw * (i + 0.5) / n
        return L + (pw * i / (n - 1) if n > 1 else pw / 2)

    def Y(v):
        return T + ph * (1 - (min(max(v, ymin), ymax) - ymin) / (ymax - ymin))

    o = [f'<svg viewBox="0 0 {w} {h}" class="graph" role="img">']
    for k in range(5):
        v = ymin + (ymax - ymin) * k / 4
        y = Y(v)
        o.append(f'<line x1="{L}" y1="{y:.1f}" x2="{w - R}" y2="{y:.1f}" class="grille"/>')
        o.append(f'<text x="{L - 6}" y="{y + 4:.1f}" text-anchor="end">{_fmt(v)}</text>')
    pas = 1 if n <= 16 else math.ceil(n / 16)
    for i in range(0, len(xs), pas):
        o.append(f'<text x="{X(i):.1f}" y="{h - 10}" text-anchor="middle">{esc(str(xs[i]))}</text>')
    ns = max(len(series), 1)
    for s in series:
        col, vs = s["couleur"], s["valeurs"]
        if kind == "barres":
            gw = pw / n * 0.8
            bw = gw / ns
            si = series.index(s)
            for i, v in enumerate(vs):
                if v is None:
                    continue
                x, y = X(i) - gw / 2 + si * bw, Y(v)
                o.append(f'<rect x="{x:.1f}" y="{y:.1f}" width="{max(bw - 1, 1):.1f}" '
                         f'height="{T + ph - y:.1f}" fill="{col}"><title>{esc(s["nom"])} · {esc(str(xs[i]))} : '
                         f'{_fmt(v)}{unite}</title></rect>')
            continue
        segs, seg = [], []
        for i, v in enumerate(vs):
            if v is None:
                if seg:
                    segs.append(seg)
                    seg = []
            else:
                seg.append(i)
        if seg:
            segs.append(seg)
        for sg in segs:
            if s.get("bas") and s.get("haut") and len(sg) > 1:
                haut = " ".join(f"{X(i):.1f},{Y(s['haut'][i]):.1f}" for i in sg)
                bas = " ".join(f"{X(i):.1f},{Y(s['bas'][i]):.1f}" for i in reversed(sg))
                o.append(f'<polygon points="{haut} {bas}" fill="{col}" opacity=".15"/>')
            pts = " ".join(f"{X(i):.1f},{Y(vs[i]):.1f}" for i in sg)
            dash = ' stroke-dasharray="5 4"' if s.get("pointille") else ""
            o.append(f'<polyline points="{pts}" fill="none" stroke="{col}" stroke-width="2"{dash}/>')
        for i, v in enumerate(vs):
            if v is not None:
                o.append(f'<circle cx="{X(i):.1f}" cy="{Y(v):.1f}" r="2.8" fill="{col}">'
                         f'<title>{esc(s["nom"])} · {esc(str(xs[i]))} : {_fmt(v)}{unite}</title></circle>')
    o.append("</svg>")
    return "".join(o)


def carte(titre, xs, series, note="", **kw):
    leg = ""
    if len(series) > 1 or (series and series[0].get("bas")):
        leg = '<div class="legende">' + "".join(
            f'<span><i style="background:{s["couleur"]}"></i>{esc(s["nom"])}</span>' for s in series) + "</div>"
    note = f'<p class="note">{note}</p>' if note else ""
    return f'<figure class="carte"><figcaption>{esc(titre)}</figcaption>{graphique(xs, series, **kw)}{leg}{note}</figure>'


def completer(valeurs, n):
    return list(valeurs) + [None] * (n - len(valeurs))


def moyenne_courbes(listes):
    if not listes:
        return []
    n = max(len(l) for l in listes)
    sortie = []
    for t in range(n):
        v = [(l[t] if t < len(l) else l[-1]) for l in listes if l]
        sortie.append(moy(v))
    return sortie


# ------------------------------------------------------------------ page HTML

CSS = """
:root{--bg:#f4f6f9;--carte:#fff;--txt:#1d2330;--muted:#667085;--bord:#e3e6ec;--grille:#e8ebf1;
--ok:#2f9e5b;--ko:#d64545;--enc:#d98e04;--accent:#2e86ab}
@media (prefers-color-scheme:dark){:root{--bg:#12151c;--carte:#1b2030;--txt:#e8ebf2;--muted:#9aa3b8;
--bord:#2a3146;--grille:#2a3146}}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--txt);font:15px/1.55 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif}
header,main{max-width:1200px;margin:0 auto;padding:0 20px}
header{padding-top:28px}
h1{margin:0;font-size:26px}
h2{margin:38px 0 6px;font-size:20px;border-bottom:2px solid var(--bord);padding-bottom:6px}
h3{margin:22px 0 8px;font-size:16px}
.sous{color:var(--muted);margin:2px 0 0}
.note{color:var(--muted);font-size:13px;margin:6px 0 0}
.kpis{display:grid;grid-template-columns:repeat(auto-fit,minmax(170px,1fr));gap:12px;margin-top:18px}
.kpi{background:var(--carte);border:1px solid var(--bord);border-radius:12px;padding:12px 16px}
.kpi b{display:block;font-size:24px}
.kpi span{color:var(--muted);font-size:13px}
.grille3{display:grid;grid-template-columns:repeat(auto-fit,minmax(340px,1fr));gap:14px}
.grille2{display:grid;grid-template-columns:repeat(auto-fit,minmax(440px,1fr));gap:14px}
.carte{margin:0;background:var(--carte);border:1px solid var(--bord);border-radius:12px;padding:12px 14px}
figcaption{font-weight:600;font-size:14px;margin-bottom:4px}
.graph{width:100%;height:auto;display:block}
.graph text{fill:var(--muted);font-size:11px}
.graph .grille{stroke:var(--grille)}
.legende{display:flex;flex-wrap:wrap;gap:6px 14px;font-size:12px;color:var(--muted);margin-top:4px}
.legende i{display:inline-block;width:10px;height:10px;border-radius:2px;margin-right:5px}
table{border-collapse:collapse;width:100%;background:var(--carte);border:1px solid var(--bord);border-radius:12px;overflow:hidden}
th,td{padding:8px 10px;border-bottom:1px solid var(--bord);text-align:left;font-size:14px}
th{background:rgba(127,127,127,.08);font-size:12px;text-transform:uppercase;letter-spacing:.03em;color:var(--muted)}
tr:last-child td{border-bottom:0}
tr.cible td{background:rgba(46,134,171,.10)}
.badge{display:inline-block;padding:2px 10px;border-radius:99px;font-size:12px;font-weight:600;color:#fff}
.badge.ko{background:var(--ko)}.badge.ok{background:var(--ok)}.badge.enc{background:var(--enc)}
.doc{display:grid;grid-template-columns:70px 1fr 60px;gap:10px;align-items:center;padding:7px 0;border-bottom:1px solid var(--bord)}
.doc small{color:var(--muted)}
.barre{background:var(--grille);border-radius:4px;height:8px}
.barre>i{display:block;height:8px;border-radius:4px;background:var(--accent)}
.fiab{font-size:11px;padding:1px 7px;border-radius:99px;border:1px solid var(--bord);color:var(--muted)}
footer{max-width:1200px;margin:40px auto;padding:0 20px;color:var(--muted);font-size:12px}
"""


def etiquette(config):
    return config[len("monde_"):] if config.startswith("monde_") else config


def badge(r):
    if r["statut"] == "effondrement":
        return f'<span class="badge ko">Effondrement jour {r["t_eff"]}</span>'
    if r["statut"] == "tient":
        return '<span class="badge ok">La Caisse tient</span>'
    return f'<span class="badge enc">En cours (jour {r["t_max"]})</span>'


def duree_txt(r):
    s = r["duree"]
    txt = f"{int(s // 60)} min {int(s % 60):02d} s" if s >= 60 else f"{s:.0f} s"
    return txt if r["duree_exacte"] else txt + " (estimée)"


def section_verdicts(runs):
    lignes = []
    for r in runs:
        fin = _fmt(r["reserves_pct"][-1], pct=True) if r["reserves_pct"] and r["reserves_pct"][-1] is not None else "n/d"
        pic = f'{_fmt(r["pic"])} (jour {r["jour_pic"]})' if r["pic"] is not None else "n/d"
        lignes.append(f'<tr><td>Run {r["run"]}</td><td>{badge(r)}</td><td>{_fmt(r["retraits_cumules"])}</td>'
                      f'<td>{fin}</td><td>{pic}</td><td>{duree_txt(r)}</td></tr>')
    return ('<table><tr><th>Run</th><th>Verdict</th><th>Retraits cumulés</th><th>Réserves finales</th>'
            '<th>Pic de croyance moyenne</th><th>Durée</th></tr>' + "".join(lignes) + "</table>")


def section_details(runs):
    out = []
    for r in runs:
        xs = r["jours"]
        c1 = carte("Réserves de la Caisse", xs,
                   [{"nom": "Réserves", "valeurs": r["reserves"], "couleur": COULEURS[0]}], w=380, h=230)
        c2 = carte("Retraits par jour", xs,
                   [{"nom": "Retraits", "valeurs": r["retraits_n"], "couleur": COULEURS[3]}],
                   kind="barres", w=380, h=230)
        series = []
        if r["nb_dec"]:
            series = [
                {"nom": "Croyance de chute (moyenne)", "valeurs": r["croy_moy"], "bas": r["croy_bas"],
                 "haut": r["croy_haut"], "couleur": COULEURS[0]},
                {"nom": "Anticipation des autres (moyenne)", "valeurs": r["ant_moy"], "bas": r["ant_bas"],
                 "haut": r["ant_haut"], "couleur": COULEURS[1], "pointille": True}]
            c3 = carte("Croyance et anticipation (± 1 écart-type entre agents)", xs, series,
                       ymin=0, ymax=1, w=380, h=230)
        else:
            c3 = '<figure class="carte"><figcaption>Croyance et anticipation</figcaption>' \
                 '<p class="note">Pas de décisions LLM dans ce run (baseline à règles).</p></figure>'
        out.append(f'<h3>Run {r["run"]} {badge(r)}</h3><div class="grille3">{c1}{c2}{c3}</div>')
    return "".join(out)


def section_comparaison_runs(runs):
    n = max(len(r["jours"]) for r in runs)
    xs = list(range(n))
    def serie(cle, nom=lambda r: f"Run {r['run']}"):
        return [{"nom": nom(r), "valeurs": completer(r[cle], n), "couleur": COULEURS[i % len(COULEURS)]}
                for i, r in enumerate(runs)]
    cartes = [
        carte("Réserves restantes (% du départ)", xs, serie("reserves_pct"), ymin=0, ymax=100, unite=" %"),
        carte("Retraits par jour", xs, serie("retraits_n")),
    ]
    if any(r["nb_dec"] for r in runs):
        cartes.append(carte("Croyance de chute moyenne", xs, serie("croy_moy"), ymin=0, ymax=1))
        cartes.append(carte("Part de décisions « retirer » (%)", xs, serie("part_retire"), ymin=0, ymax=100,
                            unite=" %"))
    return f'<div class="grille2">{"".join(cartes)}</div>'


def section_profils(runs):
    series_ret = [{"nom": f"Run {r['run']}", "valeurs": [r["prof_ret"].get(p, 0) for p in PROFILS],
                   "couleur": COULEURS[i % len(COULEURS)]} for i, r in enumerate(runs)]
    series_dec = [{"nom": f"Run {r['run']}",
                   "valeurs": [(100.0 * r["prof_dec_ret"].get(p, 0) / r["prof_dec"][p]) if r["prof_dec"].get(p) else None
                               for p in PROFILS],
                   "couleur": COULEURS[i % len(COULEURS)]} for i, r in enumerate(runs)]
    if not any(r["prof_ret"] or r["prof_dec"] for r in runs):
        return '<p class="note">Pas de profils dans ce scénario (la baseline à règles n\'a pas de profils).</p>'
    return ('<div class="grille2">'
            + carte("Retraits par profil (nombre)", PROFILS, series_ret, kind="barres")
            + carte("Décisions « retirer » par profil (%)", PROFILS, series_dec, kind="barres", ymin=0, ymax=100,
                    unite=" %")
            + "</div>")


def section_social(runs):
    lignes = []
    for r in runs:
        part = f'{100.0 * r["msgs_caisse"] / r["msgs_total"]:.0f} %' if r["msgs_total"] else "n/d"
        arts = " · ".join(f'J{t} {esc(s)} ({esc(b)})' for t, s, b in r["articles"]) or "aucun"
        lignes.append(f'<tr><td>Run {r["run"]}</td><td>{r["msgs_total"]}</td><td>{part}</td><td>{arts}</td></tr>')
    n = max(len(r["jours"]) for r in runs)
    series = [{"nom": f"Run {r['run']}", "valeurs": completer(r["msgs_j"], n), "couleur": COULEURS[i % len(COULEURS)]}
              for i, r in enumerate(runs)]
    tableau = ('<table><tr><th>Run</th><th>Conversations</th><th>Parlent de la Caisse</th>'
               '<th>Articles publiés (jour, source, ton)</th></tr>' + "".join(lignes) + "</table>")
    note = ('<p class="note">Le nombre d\'articles réellement lus par chaque agent n\'est pas enregistré dans Kafka : '
            'seule la publication de l\'article l\'est.</p>')
    return tableau + note + '<div class="grille2">' + carte("Conversations par jour", list(range(n)), series) + "</div>"


def section_docs(runs):
    total = Counter()
    for r in runs:
        total.update(r["docs"])
    if not total:
        return '<p class="note">Aucune consultation du RAG enregistrée pour ce scénario.</p>'
    top = total.most_common(10)
    mx = top[0][1]
    lignes = []
    for pid, n in top:
        p = CORPUS.get(pid, {})
        titre = esc(p.get("source", "document inconnu"))
        extrait = esc(p.get("texte", "")[:110]) + ("…" if len(p.get("texte", "")) > 110 else "")
        fiab = f' <span class="fiab">{esc(p["fiabilite"])}</span>' if p else ""
        lignes.append(f'<div class="doc"><b>{esc(pid)}</b><div>{titre}{fiab}<br><small>{extrait}</small>'
                      f'<div class="barre"><i style="width:{100 * n / mx:.0f}%"></i></div></div><span>{n}</span></div>')
    score = moy([r["score_moy"] for r in runs])
    note = f'<p class="note">Score de similarité moyen : {_fmt(score)} · {sum(r["nb_consult"] for r in runs)} consultations.</p>'
    return "".join(lignes) + note


def section_fiabilite(runs):
    lignes = []
    for r in runs:
        incoh = r["incoh_haute"] + r["incoh_basse"]
        pct = f'{100.0 * incoh / r["nb_dec"]:.0f} %' if r["nb_dec"] else "n/d"
        inc = _fmt(r["incidents"]) if r["incidents"] is not None else "non enregistré"
        inc_rag = _fmt(r["incidents_rag"]) if r["incidents_rag"] is not None else "non enregistré"
        lignes.append(f'<tr><td>Run {r["run"]}</td><td>{r["nb_dec"]}</td>'
                      f'<td>{incoh} ({pct})</td><td>{r["incoh_haute"]} / {r["incoh_basse"]}</td>'
                      f'<td>{inc}</td><td>{inc_rag}</td><td>{duree_txt(r)}</td></tr>')
    note = (f'<p class="note">Décision incohérente : croyance de chute ≥ {SEUIL_HAUT} mais l\'agent garde, '
            f'ou croyance ≤ {SEUIL_BAS} mais l\'agent retire. Les incidents du modèle (JSON invalide, erreur '
            'Ollama) ne passent par Kafka que si simulation.py publie le topic « bilans ».</p>')
    return ('<table><tr><th>Run</th><th>Décisions LLM</th><th>Incohérentes</th><th>Croyance haute→garder / basse→retirer</th>'
            '<th>Incidents modèle</th><th>Incidents RAG</th><th>Durée</th></tr>' + "".join(lignes) + "</table>" + note)


def section_scenarios(tous, config):
    lignes = []
    for cfg in sorted(tous):
        a = agreger(tous[cfg])
        cls = ' class="cible"' if cfg == config else ""
        lignes.append(
            f'<tr{cls}><td>{esc(etiquette(cfg))}</td><td>{a["n"]}</td><td>{a["effondres"]} / {a["finis"]}</td>'
            f'<td>{_fmt(a["jour_moy"])}</td><td>{_fmt(a["ret_moy"])}</td><td>{_fmt(a["pic_moy"])}</td>'
            f'<td>{_fmt(a["part_caisse"], pct=True)}</td><td>{_fmt(a["incoh"], pct=True)}</td>'
            f'<td>{_fmt(a["duree"])} s</td></tr>')
    tableau = ('<table><tr><th>Scénario</th><th>Runs</th><th>Effondrements</th><th>Jour moyen</th>'
               '<th>Retraits cumulés moy.</th><th>Pic croyance moy.</th><th>Conversations sur la Caisse</th>'
               '<th>Incohérentes</th><th>Durée moy.</th></tr>' + "".join(lignes) + "</table>")
    note = '<p class="note">Moyennes calculées sur les runs terminés ; les courbes ci-dessous aussi.</p>'
    if len(tous) < 2:
        return tableau + '<p class="note">Lance un autre scénario pour comparer.</p>'
    n = max(len(r["jours"]) for runs in tous.values() for r in runs)
    xs = list(range(n))
    def courbes(cle, **kw):
        series = []
        for i, cfg in enumerate(sorted(tous)):
            finis = [r[cle] for r in tous[cfg] if r["complet"] and any(v is not None for v in r[cle])]
            if finis:
                m = moyenne_courbes([[v for v in l] for l in finis])
                series.append({"nom": etiquette(cfg), "valeurs": completer(m, n), "couleur": COULEURS[i % len(COULEURS)]})
        return series
    cartes = [carte("Réserves restantes moyennes (% du départ)", xs, courbes("reserves_pct"), ymin=0, ymax=100,
                    unite=" %"),
              carte("Retraits par jour (moyenne)", xs, courbes("retraits_n"))]
    croy = courbes("croy_moy")
    if croy:
        cartes.append(carte("Croyance de chute moyenne", xs, croy, ymin=0, ymax=1))
    return tableau + note + f'<div class="grille2">{"".join(cartes)}</div>'


def construire_page(config, tous):
    runs = tous[config]
    a = agreger(runs)
    kpis = [
        (f'{a["n"]}', f'runs ({a["finis"]} terminés)'),
        (f'{a["effondres"]} / {a["finis"]}', "effondrements"),
        (_fmt(a["jour_moy"]), "jour moyen d'effondrement"),
        (_fmt(a["ret_moy"]), "retraits cumulés moyens"),
        (_fmt(a["pic_moy"]), "pic moyen de croyance de chute"),
    ]
    kpi_html = "".join(f'<div class="kpi"><b>{v}</b><span>{esc(t)}</span></div>' for v, t in kpis)
    maintenant = datetime.now().strftime("%d/%m/%Y à %H:%M")
    return f"""<!DOCTYPE html>
<html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>GUICHET · {esc(etiquette(config))}</title><style>{CSS}</style></head><body>
<header><h1>GUICHET · scénario « {esc(etiquette(config))} »</h1>
<p class="sous">Panique bancaire avec agents LLM · généré le {maintenant} depuis Kafka</p>
<div class="kpis">{kpi_html}</div></header><main>
<h2>Verdict de chaque run</h2>{section_verdicts(runs)}
<h2>Détail par run</h2>{section_details(runs)}
<h2>Comparaison entre les runs</h2>{section_comparaison_runs(runs)}
<h2>Retraits par profil</h2>{section_profils(runs)}
<h2>Activité sociale</h2>{section_social(runs)}
<h2>Documents les plus consultés (RAG)</h2>{section_docs(runs)}
<h2>Fiabilité</h2>{section_fiabilite(runs)}
<h2>Comparaison entre les scénarios</h2>{section_scenarios(tous, config)}
</main><footer>Émergence : une croyance moyenne qui monte alors que la bande d'écart-type se resserre signale un
consensus de panique ; une bande large indique des agents qui divergent.</footer></body></html>"""


# ------------------------------------------------------------------ point d'entrée

def nom_config(scenario):
    if scenario in ("alarmiste", "rassurant", "sans_presse"):
        return "monde_" + scenario
    return scenario


def generer(scenario="alarmiste", ouvrir=True, bootstrap=BOOTSTRAP, dossier=None, evenements=None):
    config = nom_config(scenario)
    evts = evenements if evenements is not None else lire_kafka(bootstrap)
    tous = regrouper(evts)
    if config not in tous:
        dispo = ", ".join(sorted(etiquette(c) for c in tous)) or "aucun"
        print(f"Aucun événement pour « {config} ». Scénarios disponibles dans Kafka : {dispo}")
        return None
    chemin = Path(dossier or Path(__file__).resolve().parent) / f"dashboard_{config}.html"
    chemin.write_text(construire_page(config, tous), encoding="utf-8")
    print(f"Tableau de bord écrit : {chemin}")
    if ouvrir:
        webbrowser.open(chemin.as_uri())
    return chemin


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description="Tableau de bord GUICHET")
    ap.add_argument("scenario", nargs="?", default="alarmiste",
                    help="alarmiste, rassurant, sans_presse ou un nom de config complet")
    ap.add_argument("--sans-ouvrir", action="store_true", help="ne pas ouvrir le navigateur")
    ap.add_argument("--bootstrap", default=BOOTSTRAP, help="adresse Kafka (défaut localhost:9092)")
    args = ap.parse_args()
    try:
        generer(args.scenario, ouvrir=not args.sans_ouvrir, bootstrap=args.bootstrap)
    except Exception as exc:
        print(f"Impossible de lire Kafka ({type(exc).__name__}: {exc}). "
              "Vérifie que « docker compose up -d » a démarré Kafka.")
        sys.exit(1)