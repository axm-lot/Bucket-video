#!/bin/bash
# =============================================================================
# Script d'initialisation MinIO - Configuration IAM et Buckets
# Usage: ./init-minio.sh
# =============================================================================

set -e

# Configuration
MINIO_ALIAS="myminio"
MINIO_ENDPOINT="https://s3.yourdomain.com"
MINIO_ROOT_USER="${MINIO_ROOT_USER:-minioadmin}"
MINIO_ROOT_PASSWORD="${MINIO_ROOT_PASSWORD:-minioadmin123!}"

echo "=== Configuration du client MinIO (mc) ==="
mc alias set ${MINIO_ALIAS} ${MINIO_ENDPOINT} ${MINIO_ROOT_USER} ${MINIO_ROOT_PASSWORD}

echo "=== Vérification du cluster ==="
mc admin info ${MINIO_ALIAS}

# ---------------------------------------------------------------------------
# CRÉATION DES BUCKETS
# ---------------------------------------------------------------------------
echo "=== Création des buckets ==="

# Bucket principal pour les vidéos
mc mb ${MINIO_ALIAS}/videos --ignore-existing

# Bucket pour les miniatures
mc mb ${MINIO_ALIAS}/thumbnails --ignore-existing

# Bucket pour les logs d'accès
mc mb ${MINIO_ALIAS}/access-logs --ignore-existing

# ---------------------------------------------------------------------------
# CONFIGURATION DES POLICIES IAM
# ---------------------------------------------------------------------------
echo "=== Création des policies IAM ==="

# Policy lecture seule vidéos
mc admin policy create ${MINIO_ALIAS} video-readonly ./policies/video-readonly.json

# Policy upload vidéos
mc admin policy create ${MINIO_ALIAS} video-uploader ./policies/video-uploader.json

# Policy admin complète
mc admin policy create ${MINIO_ALIAS} admin-full ./policies/admin-full.json

# ---------------------------------------------------------------------------
# CRÉATION DES UTILISATEURS DE SERVICE
# ---------------------------------------------------------------------------
echo "=== Création des utilisateurs de service ==="

# Utilisateur pour le service de streaming (lecture seule)
mc admin user add ${MINIO_ALIAS} streaming-service "$(openssl rand -base64 32)"
mc admin policy attach ${MINIO_ALIAS} video-readonly --user streaming-service

# Utilisateur pour le service d'upload
mc admin user add ${MINIO_ALIAS} upload-service "$(openssl rand -base64 32)"
mc admin policy attach ${MINIO_ALIAS} video-uploader --user upload-service

# ---------------------------------------------------------------------------
# CONFIGURATION DES ACCESS KEYS (Service Accounts)
# ---------------------------------------------------------------------------
echo "=== Création des Access Keys ==="

# Access Key pour l'API de streaming
mc admin user svcacct add ${MINIO_ALIAS} streaming-service \
    --access-key "STREAMINGACCESSKEY01" \
    --secret-key "$(openssl rand -base64 40)" \
    --policy ./policies/video-readonly.json \
    --name "streaming-api-key" \
    --description "Clé pour le service de streaming vidéo"

# Access Key pour l'upload
mc admin user svcacct add ${MINIO_ALIAS} upload-service \
    --access-key "UPLOADACCESSKEY00001" \
    --secret-key "$(openssl rand -base64 40)" \
    --policy ./policies/video-uploader.json \
    --name "upload-api-key" \
    --description "Clé pour le service d'upload vidéo"

# ---------------------------------------------------------------------------
# CONFIGURATION DU VERSIONING ET LIFECYCLE
# ---------------------------------------------------------------------------
echo "=== Configuration Versioning et Lifecycle ==="

# Activer le versioning sur le bucket vidéos
mc version enable ${MINIO_ALIAS}/videos

# Lifecycle: supprimer les anciennes versions après 30 jours
cat > /tmp/lifecycle.json << 'EOF'
{
    "Rules": [
        {
            "ID": "expire-old-versions",
            "Status": "Enabled",
            "NoncurrentVersionExpiration": {
                "NoncurrentDays": 30
            }
        },
        {
            "ID": "expire-incomplete-uploads",
            "Status": "Enabled",
            "AbortIncompleteMultipartUpload": {
                "DaysAfterInitiation": 7
            }
        }
    ]
}
EOF
mc ilm import ${MINIO_ALIAS}/videos < /tmp/lifecycle.json

# ---------------------------------------------------------------------------
# CONFIGURATION DES NOTIFICATIONS (Optionnel - Webhooks)
# ---------------------------------------------------------------------------
# mc admin config set ${MINIO_ALIAS} notify_webhook:video_events \
#     endpoint="https://api.yourdomain.com/webhooks/minio" \
#     auth_token="your-webhook-secret"

# mc event add ${MINIO_ALIAS}/videos arn:minio:sqs::video_events:webhook \
#     --event put,delete

echo "=== Vérification finale ==="
mc admin policy list ${MINIO_ALIAS}
mc admin user list ${MINIO_ALIAS}

echo ""
echo "✅ Initialisation MinIO terminée avec succès!"
echo ""
echo "⚠️  IMPORTANT: Notez les Access Keys générées ci-dessus!"
echo "    Elles ne seront plus affichées."
