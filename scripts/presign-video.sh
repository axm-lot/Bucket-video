#!/bin/bash
# =============================================================================
# Génération de Presigned URLs pour lecture de vidéos
# Usage: ./presign-video.sh <bucket> <object-path> [expiry]
# Exemple: ./presign-video.sh videos movies/film.mp4 12h
# =============================================================================

MINIO_ALIAS="${MINIO_ALIAS:-myminio}"
BUCKET="${1:-videos}"
OBJECT_PATH="${2}"
EXPIRY="${3:-1h}"  # Défaut: 1 heure

if [ -z "$OBJECT_PATH" ]; then
    echo "Usage: $0 <bucket> <object-path> [expiry]"
    echo "Expiry formats: 1s, 5m, 1h, 24h, 7d (max 7 jours)"
    exit 1
fi

# Générer l'URL présignée
PRESIGNED_URL=$(mc share download "${MINIO_ALIAS}/${BUCKET}/${OBJECT_PATH}" --expire "${EXPIRY}" 2>/dev/null | grep -oP 'https://[^\s]+')

if [ -n "$PRESIGNED_URL" ]; then
    echo "URL Presignée (expire dans ${EXPIRY}):"
    echo "$PRESIGNED_URL"
else
    echo "Erreur: Impossible de générer l'URL présignée"
    exit 1
fi
