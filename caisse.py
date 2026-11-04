class Caisse:
    def __init__(self, depots_total=1_000_000, taux_reserve=0.10):
        self.depots = depots_total
        self.reserves = depots_total * taux_reserve
        self.retraits_cumules = 0.0

    @property
    def effondree(self):
        return self.reserves <= 0

    def retirer(self, montant):
        """Retourne le montant réellement versé."""
        verse = min(montant, self.reserves)
        self.reserves -= verse
        self.depots -= verse
        self.retraits_cumules += verse
        return verse