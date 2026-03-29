# =============================================================================
# MinIO Distributed Cluster - Guide de Déploiement Production
# =============================================================================

## 📋 Checklist de Mise en Production

### 1. Pré-requis Infrastructure

- [ ] **Serveurs**: Minimum 4 nœuds (ou 1 serveur avec 8 disques)
- [ ] **Disques**: SSD/NVMe recommandé, XFS formaté
- [ ] **Réseau**: 10Gbps entre nœuds, faible latence
- [ ] **RAM**: 16GB+ par nœud pour gros fichiers
- [ ] **DNS**: `s3.yourdomain.com` et `console.yourdomain.com` configurés

### 2. Préparation Système

```bash
# 1. Créer les points de montage
sudo mkdir -p /mnt/disk{1..8}

# 2. Formater les disques en XFS
for disk in /dev/sd{b..i}; do
    sudo mkfs.xfs -f -L minio-data $disk
done

# 3. Monter avec options optimisées (ajouter dans /etc/fstab)
# /dev/sdb /mnt/disk1 xfs defaults,noatime,nodiratime 0 2

# 4. Créer les répertoires de données
sudo mkdir -p /mnt/disk{1..8}/minio{1..4}-data{1..2}
sudo chown -R 1000:1000 /mnt/disk*

# 5. Appliquer le tuning système
sudo ./scripts/system-tuning.sh
sudo reboot
```

### 3. Configuration Réseau/DNS

```bash
# Vérifier la résolution DNS
dig s3.yourdomain.com
dig console.yourdomain.com

# Ouvrir les ports firewall
sudo ufw allow 80/tcp    # HTTP (redirection)
sudo ufw allow 443/tcp   # HTTPS
sudo ufw allow 9000/tcp  # MinIO API (interne)
sudo ufw allow 9001/tcp  # MinIO Console (interne)
```

### 4. Certificats TLS

**Option A: Let's Encrypt (recommandé)**
```yaml
# Dans docker-compose.yml, décommenter:
- "--certificatesresolvers.letsencrypt.acme.tlschallenge=true"
- "--certificatesresolvers.letsencrypt.acme.email=admin@yourdomain.com"
```

**Option B: Certificats auto-signés (dev/test)**
```bash
cd certs/
openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
    -keyout server.key -out server.crt \
    -subj "/CN=s3.yourdomain.com"
```

### 5. Déploiement

```bash
cd minio-cluster/

# 1. Éditer les variables d'environnement
nano .env

# 2. Valider la configuration
docker-compose config

# 3. Démarrer le cluster
docker-compose up -d

# 4. Vérifier les logs
docker-compose logs -f minio1

# 5. Attendre que le cluster soit healthy
docker-compose ps
```

### 6. Initialisation MinIO

```bash
# Installer mc (MinIO Client)
wget https://dl.min.io/client/mc/release/linux-amd64/mc
chmod +x mc && sudo mv mc /usr/local/bin/

# Exécuter l'initialisation
chmod +x scripts/init-minio.sh
./scripts/init-minio.sh
```

### 7. Tests de Validation

```bash
# Vérifier le statut du cluster
mc admin info myminio

# Test d'upload
dd if=/dev/urandom of=/tmp/test-video.mp4 bs=1M count=100
mc cp /tmp/test-video.mp4 myminio/videos/test/

# Test de presigned URL
./scripts/presign-video.sh videos test/test-video.mp4 1h

# Test de téléchargement
curl -o /tmp/downloaded.mp4 "<presigned-url>"
md5sum /tmp/test-video.mp4 /tmp/downloaded.mp4

# Test de performance
mc admin speedtest myminio
```

### 8. Monitoring

```bash
# Vérifier que les métriques sont exposées
curl -s https://s3.yourdomain.com/minio/v2/metrics/cluster | head -20

# Intégrer avec Prometheus
# Copier config/prometheus.yml dans votre configuration Prometheus

# Dashboard Grafana recommandé:
# https://grafana.com/grafana/dashboards/13502-minio-dashboard/
```

---

## 🔐 Sécurité - Bonnes Pratiques

### Access Keys

| Service | Access Key | Policy | Usage |
|---------|------------|--------|-------|
| streaming-service | STREAMINGACCESSKEY01 | video-readonly | Lecture vidéos |
| upload-service | UPLOADACCESSKEY00001 | video-uploader | Upload vidéos |

### Presigned URLs

```python
# Côté serveur - génération sécurisée
url = client.generate_presigned_url(
    'get_object',
    Params={'Bucket': 'videos', 'Key': 'film.mp4'},
    ExpiresIn=3600  # 1 heure max pour streaming
)

# Côté client - utilisation directe
# <video src="${presigned_url}" />
```

### Checklist Sécurité

- [ ] Changer `MINIO_ROOT_USER` et `MINIO_ROOT_PASSWORD`
- [ ] Générer des Access Keys uniques par service
- [ ] Ne jamais rendre les buckets publics
- [ ] Utiliser HTTPS exclusivement
- [ ] Limiter l'expiration des presigned URLs (max 24h pour vidéos)
- [ ] Activer le versioning sur les buckets critiques
- [ ] Configurer les lifecycle rules pour nettoyer les uploads incomplets

---

## 🎬 Optimisation Vidéo

### Configuration recommandée

| Paramètre | Valeur | Raison |
|-----------|--------|--------|
| Part size multipart | 64-128 MB | Équilibre réseau/mémoire |
| Presigned URL expiry | 1-4h | Sécurité vs UX |
| Concurrent uploads | 4-8 threads | Saturer la bande passante |

### Upload de gros fichiers (>1GB)

```python
# Utiliser le multipart upload
from boto3.s3.transfer import TransferConfig

config = TransferConfig(
    multipart_threshold=100 * 1024 * 1024,  # 100MB
    max_concurrency=10,
    multipart_chunksize=64 * 1024 * 1024,   # 64MB par partie
)

s3.upload_file('video.mp4', 'videos', 'video.mp4', Config=config)
```

---

## 📊 Métriques Clés à Surveiller

| Métrique | Seuil Alerte | Action |
|----------|--------------|--------|
| `minio_cluster_nodes_offline_total` | > 0 | Vérifier le nœud |
| `minio_cluster_drive_offline_total` | > 0 | Remplacer le disque |
| `minio_cluster_capacity_usable_free_bytes` | < 15% | Ajouter du stockage |
| `minio_s3_requests_ttfb_seconds` P95 | > 1s | Investiguer latence |

---

## 🛠 Commandes Utiles

```bash
# Statut du cluster
mc admin info myminio

# Lister les buckets
mc ls myminio

# Vérifier l'intégrité (healing)
mc admin heal myminio --dry-run

# Voir les erreurs
mc admin console myminio

# Backup de la configuration
mc admin cluster bucket export myminio

# Performance test
mc admin speedtest myminio --duration 60s
```

---

## 📁 Structure des Fichiers

```
minio-cluster/
├── docker-compose.yml      # Stack complète
├── .env                    # Variables (NE PAS COMMITER)
├── config/
│   ├── traefik/
│   │   └── tls.yml        # Config TLS Traefik
│   ├── prometheus.yml      # Scrape config
│   └── minio_alerts.yml    # Règles d'alerte
├── policies/
│   ├── video-readonly.json # Policy lecture
│   ├── video-uploader.json # Policy upload
│   └── admin-full.json     # Policy admin
├── scripts/
│   ├── init-minio.sh       # Initialisation
│   ├── presign-video.sh    # Génération URLs
│   ├── presign_example.py  # Exemple Python
│   └── system-tuning.sh    # Tuning OS
└── certs/                  # Certificats TLS
```
