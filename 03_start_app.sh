#!/bin/bash
# =============================================================================
# JOB 3 — Lancement de l'application GMAO
# 1. Restore base PostgreSQL via restore.sh
# 2. Démarrage Spring Boot backend  (port 8080)
# 3. Démarrage React frontend       (port 3000)
# =============================================================================
set -euo pipefail
LOG="/tmp/start_app.log"
exec > >(tee -a "$LOG") 2>&1

echo "============================================"
echo "  JOB 3 — DÉMARRAGE GMAO  $(date)"
echo "============================================"

BACKUP_FILE="gmao_backup_20260324_1458.sql"
BACKEND_DIR="$HOME/gmao-backend"
FRONTEND_DIR="$HOME/gmao-frontend"

# ── Vérifications préalables ──────────────────────────────────────────────────
echo ""
echo "[0/4] Vérifications préalables..."
[ -d "$BACKEND_DIR" ]  || { echo "❌ $BACKEND_DIR introuvable. Lance 02_post_install.sh d'abord."; exit 1; }
[ -d "$FRONTEND_DIR" ] || { echo "❌ $FRONTEND_DIR introuvable. Lance 02_post_install.sh d'abord."; exit 1; }
[ -f "$BACKEND_DIR/restore.sh" ] || { echo "❌ restore.sh introuvable dans $BACKEND_DIR"; exit 1; }
[ -f "$BACKEND_DIR/$BACKUP_FILE" ] || { echo "❌ $BACKUP_FILE introuvable dans $BACKEND_DIR"; exit 1; }
echo "✅ Tous les fichiers sont présents"

# ── [1/4] Préparation PostgreSQL ─────────────────────────────────────────────
echo ""
echo "[1/4] Préparation de la base de données PostgreSQL..."
sudo systemctl start postgresql
sudo systemctl status postgresql --no-pager

# Création du rôle postgres si besoin (AWS Academy : user ubuntu)
sudo -u postgres psql -c "\du" | grep -q "ubuntu" || \
  sudo -u postgres psql -c "CREATE ROLE ubuntu WITH SUPERUSER LOGIN PASSWORD 'ubuntu';" 2>/dev/null || true

# ── [2/4] Restore de la base de données ──────────────────────────────────────
echo ""
echo "[2/4] Restauration de la base PostgreSQL ($BACKUP_FILE)..."
cd "$BACKEND_DIR"
chmod +x ./restore.sh
# restore.sh s'exécute en tant que postgres pour les droits pg_restore
sudo -u postgres bash -c "cd $BACKEND_DIR && ./restore.sh $BACKUP_FILE"
echo "✅ Base de données restaurée"

# ── [3/4] Démarrage Spring Boot (backend) ─────────────────────────────────────
echo ""
echo "[3/4] Démarrage du backend Spring Boot (port 8080)..."
cd "$BACKEND_DIR"

# Arrêt de tout process existant sur le port 8080
fuser -k 8080/tcp 2>/dev/null || true

nohup mvn spring-boot:run > /tmp/gmao-backend.log 2>&1 &
BACKEND_PID=$!
echo "$BACKEND_PID" > /tmp/gmao-backend.pid
echo "Backend lancé (PID $BACKEND_PID) — attente démarrage (60s max)..."

for i in $(seq 1 60); do
  if curl -s http://localhost:8080/actuator/health > /dev/null 2>&1 || \
     curl -s http://localhost:8080 > /dev/null 2>&1; then
    echo "✅ Backend disponible sur le port 8080"
    break
  fi
  echo -n "."
  sleep 1
done
echo ""

# ── [4/4] Démarrage React (frontend) ──────────────────────────────────────────
echo ""
echo "[4/4] Démarrage du frontend React (port 3000)..."
cd "$FRONTEND_DIR"

# Arrêt de tout process existant sur le port 3000
fuser -k 3000/tcp 2>/dev/null || true

# Installation des dépendances si absentes
if [ ! -d "node_modules" ]; then
  echo "Installation des dépendances npm..."
  npm install
fi

# Variable d'env pour désactiver l'ouverture auto du navigateur
export BROWSER=none

nohup npm start -- --disable-host-check > /tmp/gmao-frontend.log 2>&1 &
FRONTEND_PID=$!
echo "$FRONTEND_PID" > /tmp/gmao-frontend.pid
echo "Frontend lancé (PID $FRONTEND_PID) — attente démarrage (60s max)..."

for i in $(seq 1 60); do
  if curl -s http://localhost:3000 > /dev/null 2>&1; then
    echo "✅ Frontend disponible sur le port 3000"
    break
  fi
  echo -n "."
  sleep 1
done
echo ""

# ── Résumé ────────────────────────────────────────────────────────────────────
PUBLIC_IP=$(curl -s http://169.254.169.254/latest/meta-data/public-ipv4 2>/dev/null || echo "VOTRE_IP")

echo ""
echo "╔══════════════════════════════════════════════════╗"
echo "║        APPLICATION GMAO DÉMARRÉE ✅              ║"
echo "╠══════════════════════════════════════════════════╣"
echo "║  Backend  →  http://$PUBLIC_IP:8080         ║"
echo "║  Frontend →  http://$PUBLIC_IP:3000         ║"
echo "╠══════════════════════════════════════════════════╣"
echo "║  Logs backend  : tail -f /tmp/gmao-backend.log  ║"
echo "║  Logs frontend : tail -f /tmp/gmao-frontend.log ║"
echo "╠══════════════════════════════════════════════════╣"
echo "║  Arrêter :                                       ║"
echo "║    kill \$(cat /tmp/gmao-backend.pid)            ║"
echo "║    kill \$(cat /tmp/gmao-frontend.pid)           ║"
echo "╚══════════════════════════════════════════════════╝"
