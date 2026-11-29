#!/usr/bin/env bash
set -euo pipefail

GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m'

SCORE=0
TOTAL=5

echo "============================================================"
echo "  AUDIT DE SÉCURITÉ & DISPONIBILITÉ — NŒUD ETHEREUM PoS"
echo "============================================================"
echo ""

# Vérifie que les conteneurs tournent
if ! docker inspect eth-geth >/dev/null 2>&1 || ! docker inspect eth-lighthouse-bn >/dev/null 2>&1 || ! docker inspect eth-lighthouse-vc >/dev/null 2>&1; then
  echo -e "${RED}[ERREUR] Les conteneurs ne sont pas démarrés. Lance : docker compose up -d${NC}"
  exit 1
fi

# ------------------------------------------------------------
# FAILLE 1 : Port JSON-RPC 8545 restreint à 127.0.0.1
# ------------------------------------------------------------
PORT_8545=$(docker compose port geth 8545 2>/dev/null || true)
if echo "$PORT_8545" | grep -q '^127\.0\.0\.1:8545$'; then
  echo -e "${GREEN}[OK] F1 — JSON-RPC (:8545) restreint à localhost ($PORT_8545)${NC}"
  SCORE=$((SCORE + 1))
else
  echo -e "${RED}[KO] F1 — JSON-RPC (:8545) exposé publiquement (${PORT_8545:-absent}) — attendu 127.0.0.1:8545${NC}"
fi

# ------------------------------------------------------------
# FAILLE 2 : APIs admin/debug désactivées et pas de corsdomain=*
# ------------------------------------------------------------
ADMIN_RESP=$(curl -s -X POST http://127.0.0.1:8545 \
  -H "Content-Type: application/json" \
  -d '{"jsonrpc":"2.0","method":"admin_nodeInfo","params":[],"id":1}' || true)
HAS_CORS_STAR=$(grep -E -- '--http\.corsdomain=\*' docker-compose.yml || true)
if echo "$ADMIN_RESP" | grep -q '"error"' && [ -z "$HAS_CORS_STAR" ]; then
  echo -e "${GREEN}[OK] F2 — APIs d'admin (admin/debug) désactivées et CORS '*' supprimé${NC}"
  SCORE=$((SCORE + 1))
else
  echo -e "${RED}[KO] F2 — APIs d'admin ou CORS '*' encore actifs (admin_nodeInfo doit être refusé)${NC}"
fi

# ------------------------------------------------------------
# FAILLE 3 : Engine API (:8551) non exposée + jwt.hex fort (600) + :ro
# ------------------------------------------------------------
PORT_8551=$(docker compose port geth 8551 2>/dev/null || true)
JWT_VAL=$(tr -d '\r\n' < ./secrets/jwt.hex 2>/dev/null || true)
JWT_PERM=$(stat -c '%a' ./secrets/jwt.hex 2>/dev/null || stat -f '%Lp' ./secrets/jwt.hex 2>/dev/null || echo "000")
GETH_JWT_RW=$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/secrets/jwt.hex"}}{{.RW}}{{end}}{{end}}' eth-geth)
BN_JWT_RW=$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/secrets/jwt.hex"}}{{.RW}}{{end}}{{end}}' eth-lighthouse-bn)

if [ -z "$PORT_8551" ] && [ ${#JWT_VAL} -eq 64 ] && [ "$JWT_VAL" != "0000000000000000000000000000000000000000000000000000000000000000" ] && [ "$JWT_PERM" = "600" ] && [ "$GETH_JWT_RW" = "false" ] && [ "$BN_JWT_RW" = "false" ]; then
  echo -e "${GREEN}[OK] F3 — Engine API (:8551) interne uniquement, jwt.hex aléatoire (chmod 600) et monté en :ro${NC}"
  SCORE=$((SCORE + 1))
else
  echo -e "${RED}[KO] F3 — Engine API (:8551) ou secret jwt.hex vulnérable (port='${PORT_8551:-none}', perm=$JWT_PERM, geth_rw=$GETH_JWT_RW, bn_rw=$BN_JWT_RW)${NC}"
fi

# ------------------------------------------------------------
# FAILLE 4 : Pas de privileged:true + no-new-privileges + Beacon 5052 local
# ------------------------------------------------------------
GETH_PRIV=$(docker inspect -f '{{.HostConfig.Privileged}}' eth-geth)
GETH_SEC=$(docker inspect -f '{{.HostConfig.SecurityOpt}}' eth-geth)
PORT_5052=$(docker compose port lighthouse-bn 5052 2>/dev/null || true)

if [ "$GETH_PRIV" = "false" ] && echo "$GETH_SEC" | grep -q 'no-new-privileges:true' && echo "$PORT_5052" | grep -q '^127\.0\.0\.1:5052$'; then
  echo -e "${GREEN}[OK] F4 — Conteneur non-privilégié (no-new-privileges) et Beacon API (:5052) locale${NC}"
  SCORE=$((SCORE + 1))
else
  echo -e "${RED}[KO] F4 — Conteneur privilégié ou Beacon API exposée (privileged=$GETH_PRIV, sec=$GETH_SEC, 5052=${PORT_5052:-none})${NC}"
fi

# ------------------------------------------------------------
# FAILLE 5 : Politique de redémarrage + rotation des logs
# ------------------------------------------------------------
R1=$(docker inspect -f '{{.HostConfig.RestartPolicy.Name}}' eth-geth)
R2=$(docker inspect -f '{{.HostConfig.RestartPolicy.Name}}' eth-lighthouse-bn)
R3=$(docker inspect -f '{{.HostConfig.RestartPolicy.Name}}' eth-lighthouse-vc)
LOG_GETH=$(docker inspect -f '{{index .HostConfig.LogConfig.Config "max-size"}}' eth-geth 2>/dev/null || true)

if [ "$R1" = "unless-stopped" ] && [ "$R2" = "unless-stopped" ] && [ "$R3" = "unless-stopped" ] && [ -n "$LOG_GETH" ]; then
  echo -e "${GREEN}[OK] F5 — Résilience active (restart=unless-stopped) et rotation des logs ($LOG_GETH)${NC}"
  SCORE=$((SCORE + 1))
else
  echo -e "${RED}[KO] F5 — Résilience insuffisante (restart=$R1/$R2/$R3, log max-size=${LOG_GETH:-absent})${NC}"
fi

echo ""
echo "------------------------------------------------------------"
echo "  Vérification fonctionnelle du nœud (Chain ID + EL/CL)"
echo "------------------------------------------------------------"
CHAIN_RESP=$(curl -s -X POST http://127.0.0.1:8545 -H "Content-Type: application/json" -d '{"jsonrpc":"2.0","method":"eth_chainId","params":[],"id":1}' || true)
SYNC_RESP=$(curl -s http://127.0.0.1:5052/eth/v1/node/syncing || true)

if echo "$CHAIN_RESP" | grep -q '0x7e7e' && echo "$SYNC_RESP" | grep -q '"el_offline":false'; then
  echo -e "${GREEN}[OK] Fonctionnel — Chain ID 0x7e7e et dialogue Engine API actif (el_offline=false)${NC}"
else
  echo -e "${YELLOW}[INFO] Fonctionnel — Attends 15 s si le nœud vient de démarrer, ou vérifie les logs.${NC}"
fi

echo ""
echo "============================================================"
echo "  SCORE FINAL : $SCORE / $TOTAL failles corrigées"
echo "============================================================"
if [ "$SCORE" -eq "$TOTAL" ]; then
  echo -e "${GREEN}Bravo ! Ton nœud est conforme et opérationnel.${NC}"
  exit 0
else
  exit 1
fi
