# FYC ESGI — Cas Pratique S4.4 : Audit et Sécurisation d'un Nœud Ethereum PoS

Mise en situation professionnelle (**45 min** — suite directe du TP de déploiement **S4.2**).  
Une PME Web3 vient de déployer en urgence un nœud Ethereum Proof-of-Stake conteneurisé (`geth` + `lighthouse-bn` + `lighthouse-vc`, Chain ID `32382`). Votre mission d'**Auditeur Cybersécurité Infrastructure** consiste à :

1. **Détecter les 5 failles critiques (sécurité & disponibilité)** présentes dans `docker-compose.yml` et `secrets/jwt.hex` ;
2. **Prouver l'exposition** à l'aide de commandes d'audit (`docker compose ps`, `curl`, `docker inspect`, `ls -l`) ;
3. **Rédiger votre rapport** dans `grille-audit.md` puis **corriger la configuration** ;
4. **Valider `5 / 5`** avec `./scripts/audit-check.sh` tout en gardant le nœud opérationnel (`el_offline=false`).

---

## Étape 1 — Initialiser et démarrer le lab vulnérable

```bash
chmod +x ./scripts/*.sh
./scripts/init-lab.sh
docker compose up -d
```

> **Note (enchaînement S4.2 → S4.4) :** `./scripts/init-lab.sh` supprime automatiquement d'éventuels anciens conteneurs S4.2 (`eth-geth`, `eth-lighthouse-bn`, `eth-lighthouse-vc`) pour éviter tout conflit de nom Docker au démarrage.

Patientez ~15 secondes puis vérifiez que les 3 conteneurs tournent :

```bash
docker compose ps
```

---

## Étape 2 — Auditer et prouver les failles

Inspectez `docker-compose.yml` et exécutez ces commandes de diagnostic :

```bash
# 1. Ports exposés sur l'hôte (repérez les 0.0.0.0)
docker compose ps

# 2. Tester si l'API d'administration Geth répond sans restriction
curl -s -X POST http://127.0.0.1:8545 \
  -H "Content-Type: application/json" \
  -d '{"jsonrpc":"2.0","method":"admin_nodeInfo","params":[],"id":1}' | head -c 300

# 3. Inspecter le secret Engine API jwt.hex
ls -la ./secrets/jwt.hex && cat ./secrets/jwt.hex && echo ""

# 4. Inspecter les privilèges, la politique de redémarrage et les logs de eth-geth
docker inspect -f 'Privileged={{.HostConfig.Privileged}} SecurityOpt={{.HostConfig.SecurityOpt}} Restart={{.HostConfig.RestartPolicy.Name}} LogMax={{index .HostConfig.LogConfig.Config "max-size"}}' eth-geth

# 5. Lancer l'auto-vérification initiale (doit afficher 0 / 5)
./scripts/audit-check.sh
```

---

## Étape 3 — Durcir la configuration

Modifiez `docker-compose.yml` et `secrets/jwt.hex` pour corriger les 5 failles identifiées, puis régénérez le secret JWT et redémarrez la stack :

```bash
# Régénérer un secret fort (32 octets aléatoires) avec droits stricts 600
openssl rand -hex 32 | tr -d "\n" > ./secrets/jwt.hex
chmod 600 ./secrets/jwt.hex

# Recréer les conteneurs avec votre docker-compose.yml corrigé
docker compose up -d --force-recreate
```

---

## Étape 4 — Valider `5 / 5`

Attendez ~15 secondes après le redémarrage et lancez :

```bash
./scripts/audit-check.sh
```

Complétez ensuite `grille-audit.md` et vérifiez votre solution avec `solution/docker-compose.hardened.yml`.
