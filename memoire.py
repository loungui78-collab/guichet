import os
import psycopg

# Même base PostgreSQL (avec pgvector) que le RAG : docker compose up -d la démarre sur le port 5433.
DSN = os.environ.get(
    "GUICHET_DSN",
    "host=localhost port=5433 dbname=guichet user=postgres password=guichet "
    "sslmode=disable gssencmode=disable")


class Memoire:
    def __init__(self):
        self.conn = psycopg.connect(DSN, autocommit=True)
        self.conn.execute("""
            CREATE TABLE IF NOT EXISTS memoire_agent (
                id SERIAL PRIMARY KEY,
                config TEXT, run_id INT, agent TEXT, temps_sim INT,
                type TEXT, contenu TEXT,
                ts_reel TIMESTAMPTZ DEFAULT now())""")
        self.conn.execute(
            "CREATE INDEX IF NOT EXISTS idx_mem ON memoire_agent (config, run_id, agent, id)")

    def effacer(self, config):
        self.conn.execute("DELETE FROM memoire_agent WHERE config = %s", (config,))

    def ajouter(self, config, run, agent, t, type_, contenu):
        self.conn.execute(
            "INSERT INTO memoire_agent (config, run_id, agent, temps_sim, type, contenu) "
            "VALUES (%s, %s, %s, %s, %s, %s)",
            (config, run, agent, t, type_, contenu))

    def derniers(self, config, run, agent, type_="observation", k=3):
        lignes = self.conn.execute(
            "SELECT contenu FROM memoire_agent "
            "WHERE config = %s AND run_id = %s AND agent = %s AND type = %s "
            "ORDER BY id DESC LIMIT %s",
            (config, run, agent, type_, k)).fetchall()
        return [l[0] for l in reversed(lignes)]
