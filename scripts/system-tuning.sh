#!/bin/bash
# =============================================================================
# Tuning Système pour MinIO - Fichiers volumineux (Vidéos)
# Exécuter en tant que root sur chaque nœud
# =============================================================================

set -e

echo "=== Tuning Système pour MinIO (Stockage Vidéo) ==="

# ---------------------------------------------------------------------------
# 1. LIMITES DE FICHIERS (ulimit)
# ---------------------------------------------------------------------------
echo ">>> Configuration des limites de fichiers..."

cat >> /etc/security/limits.conf << 'EOF'
# MinIO - Limites pour fichiers volumineux
*    soft    nofile    1048576
*    hard    nofile    1048576
*    soft    nproc     65535
*    hard    nproc     65535
root soft    nofile    1048576
root hard    nofile    1048576
EOF

# Pour systemd
mkdir -p /etc/systemd/system/docker.service.d/
cat > /etc/systemd/system/docker.service.d/limits.conf << 'EOF'
[Service]
LimitNOFILE=1048576
LimitNPROC=65535
EOF

# ---------------------------------------------------------------------------
# 2. PARAMÈTRES KERNEL (sysctl)
# ---------------------------------------------------------------------------
echo ">>> Configuration des paramètres kernel..."

cat > /etc/sysctl.d/99-minio-tuning.conf << 'EOF'
# =============================================================================
# MinIO Performance Tuning - Stockage Vidéo Haute Performance
# =============================================================================

# --- RÉSEAU ---
# Augmenter les buffers TCP pour gros fichiers
net.core.rmem_max = 134217728
net.core.wmem_max = 134217728
net.core.rmem_default = 16777216
net.core.wmem_default = 16777216
net.ipv4.tcp_rmem = 4096 87380 134217728
net.ipv4.tcp_wmem = 4096 87380 134217728

# Backlog de connexions
net.core.somaxconn = 65535
net.core.netdev_max_backlog = 65535
net.ipv4.tcp_max_syn_backlog = 65535

# Réutilisation des connexions
net.ipv4.tcp_tw_reuse = 1
net.ipv4.tcp_fin_timeout = 15

# Keepalive agressif
net.ipv4.tcp_keepalive_time = 300
net.ipv4.tcp_keepalive_probes = 5
net.ipv4.tcp_keepalive_intvl = 15

# --- MÉMOIRE VIRTUELLE ---
# Réduire le swappiness (préférer la RAM)
vm.swappiness = 10

# Ratio dirty pages (pour gros fichiers)
vm.dirty_ratio = 40
vm.dirty_background_ratio = 10

# Délai d'écriture plus long pour batching
vm.dirty_expire_centisecs = 3000
vm.dirty_writeback_centisecs = 500

# Plus de mémoire pour les métadonnées
vm.vfs_cache_pressure = 50

# --- SYSTÈME DE FICHIERS ---
# Augmenter le nombre de fichiers surveillés
fs.file-max = 2097152
fs.nr_open = 2097152
fs.inotify.max_user_watches = 1048576
fs.inotify.max_user_instances = 8192

# AIO pour les opérations asynchrones
fs.aio-max-nr = 1048576
EOF

# Appliquer immédiatement
sysctl -p /etc/sysctl.d/99-minio-tuning.conf

# ---------------------------------------------------------------------------
# 3. SCHEDULER I/O (pour SSD/NVMe)
# ---------------------------------------------------------------------------
echo ">>> Configuration du scheduler I/O..."

# Identifier les disques et configurer le scheduler optimal
for disk in $(lsblk -d -o NAME,TYPE | grep disk | awk '{print $1}'); do
    # none/mq-deadline pour NVMe/SSD, deadline pour HDD
    if [[ $(cat /sys/block/$disk/queue/rotational) == "0" ]]; then
        echo "mq-deadline" > /sys/block/$disk/queue/scheduler 2>/dev/null || \
        echo "none" > /sys/block/$disk/queue/scheduler 2>/dev/null || true
        echo "SSD/NVMe $disk: scheduler configuré"
    else
        echo "deadline" > /sys/block/$disk/queue/scheduler 2>/dev/null || \
        echo "mq-deadline" > /sys/block/$disk/queue/scheduler 2>/dev/null || true
        echo "HDD $disk: scheduler configuré"
    fi
    
    # Augmenter la queue depth
    echo 256 > /sys/block/$disk/queue/nr_requests 2>/dev/null || true
done

# ---------------------------------------------------------------------------
# 4. TRANSPARENT HUGE PAGES (Désactiver pour MinIO)
# ---------------------------------------------------------------------------
echo ">>> Désactivation de Transparent Huge Pages..."

echo never > /sys/kernel/mm/transparent_hugepage/enabled
echo never > /sys/kernel/mm/transparent_hugepage/defrag

# Persister via service systemd
cat > /etc/systemd/system/disable-thp.service << 'EOF'
[Unit]
Description=Disable Transparent Huge Pages
After=sysinit.target local-fs.target

[Service]
Type=oneshot
ExecStart=/bin/sh -c 'echo never > /sys/kernel/mm/transparent_hugepage/enabled && echo never > /sys/kernel/mm/transparent_hugepage/defrag'
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable disable-thp.service

# ---------------------------------------------------------------------------
# 5. CONFIGURATION XFS (Recommandé pour MinIO)
# ---------------------------------------------------------------------------
echo ">>> Recommandations pour le système de fichiers..."

cat << 'EOF'

📁 RECOMMANDATIONS SYSTÈME DE FICHIERS:

1. Utilisez XFS pour les volumes de données MinIO:
   mkfs.xfs -f -L minio-data /dev/sdX

2. Options de montage optimales dans /etc/fstab:
   /dev/sdX /mnt/diskN xfs defaults,noatime,nodiratime,logbufs=8,logbsize=256k,largeio,inode64 0 2

3. Pour les SSD/NVMe, ajoutez 'discard' ou configurez fstrim.timer:
   systemctl enable fstrim.timer

EOF

# ---------------------------------------------------------------------------
# 6. REDÉMARRER LES SERVICES
# ---------------------------------------------------------------------------
echo ""
echo "=== Tuning terminé ==="
echo ""
echo "⚠️  ACTIONS REQUISES:"
echo "   1. Redémarrer Docker: systemctl restart docker"
echo "   2. Redémarrer le système pour appliquer tous les changements"
echo "   3. Vérifier les limites: ulimit -a"
echo ""
