#!/usr/bin/env bash
set -euo pipefail

echo "[1/5] Nettoyage et création des répertoires de travail..."
# Supprime d'éventuels anciens conteneurs S4.2 ou d'une précédente exécution (évite tout conflit de nom)
docker rm -f eth-geth eth-lighthouse-bn eth-lighthouse-vc >/dev/null 2>&1 || true
docker run --rm -v "$(pwd):/work" alpine:3.20 sh -c "rm -rf /work/data /work/secrets /work/generated"
mkdir -p ./data/geth ./data/lighthouse-bn ./data/lighthouse-vc ./secrets ./generated

echo "[2/5] Génération volontaire d'un secret JWT faible (pour le scénario d'audit)..."
printf '0000000000000000000000000000000000000000000000000000000000000000' > ./secrets/jwt.hex
chmod 644 ./secrets/jwt.hex

echo "[3/5] Génération de la genèse PoS synchronisée (EL + CL)..."
docker run --rm \
  -v "$(pwd)/generated:/data" \
  -v "$(pwd)/config/values.env:/config/values.env:ro" \
  ethpandaops/ethereum-genesis-generator:master all

# Fix compatibilité Lighthouse v6 (ajout propre avec retour à la ligne via conteneur alpine)
docker run --rm -v "$(pwd)/generated:/data" alpine:3.20 sh -c \
  "if ! grep -q '^SECONDS_PER_SLOT:' /data/metadata/config.yaml; then printf '\nSECONDS_PER_SLOT: 12\n' >> /data/metadata/config.yaml; fi"

echo "[4/5] Génération des 4 keystores validateurs..."
MNEMONIC=$(grep 'mnemonic:' ./generated/metadata/mnemonics.yaml | head -n1 | sed -E 's/.*mnemonic:[[:space:]]*"([^"]+)".*/\1/')
docker run --rm \
  --entrypoint eth2-val-tools \
  -v "$(pwd)/generated:/data" \
  ethpandaops/ethereum-genesis-generator:master \
  keystores \
  --insecure \
  --out-loc=/data/validator_keys \
  --source-min=0 \
  --source-max=4 \
  --source-mnemonic="$MNEMONIC"

echo "[5/5] Initialisation de la base Geth avec genesis.json..."
docker run --rm \
  -v "$(pwd)/data/geth:/execution-data" \
  -v "$(pwd)/generated/metadata:/config:ro" \
  ethereum/client-go:v1.14.12 \
  --datadir=/execution-data init /config/genesis.json

echo ""
echo "✅ Lab vulnérable initialisé (Chain ID 32382)."
echo "   Lance maintenant : docker compose up -d"
echo "   Puis audite la stack avant de lancer : ./scripts/audit-check.sh"
