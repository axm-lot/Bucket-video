#!/usr/bin/env python3
"""
Exemple d'utilisation des Presigned URLs pour streaming vidéo.
Usage: python presign_example.py

Ce script montre comment générer des URLs présignées côté serveur
pour permettre aux clients de lire des vidéos sans accès direct au bucket.
"""

import boto3
from botocore.config import Config
from datetime import datetime, timedelta
import os

# Configuration MinIO
MINIO_ENDPOINT = os.getenv("MINIO_ENDPOINT", "https://s3.yourdomain.com")
MINIO_ACCESS_KEY = os.getenv("MINIO_ACCESS_KEY", "STREAMINGACCESSKEY01")
MINIO_SECRET_KEY = os.getenv("MINIO_SECRET_KEY", "your-secret-key")
BUCKET_NAME = "videos"


def get_minio_client():
    """Créer un client S3 compatible MinIO."""
    return boto3.client(
        "s3",
        endpoint_url=MINIO_ENDPOINT,
        aws_access_key_id=MINIO_ACCESS_KEY,
        aws_secret_access_key=MINIO_SECRET_KEY,
        config=Config(
            signature_version="s3v4",
            s3={"addressing_style": "path"},
        ),
        region_name="us-east-1",  # Requis mais ignoré par MinIO
    )


def generate_presigned_url(
    object_key: str,
    expiration_seconds: int = 3600,
    response_content_type: str = None,
) -> str:
    """
    Génère une URL présignée pour lecture d'un objet.
    
    Args:
        object_key: Chemin de l'objet dans le bucket (ex: "movies/film.mp4")
        expiration_seconds: Durée de validité en secondes (défaut: 1h)
        response_content_type: Content-Type forcé pour la réponse
    
    Returns:
        URL présignée permettant un accès temporaire
    """
    client = get_minio_client()
    
    params = {
        "Bucket": BUCKET_NAME,
        "Key": object_key,
    }
    
    # Forcer le Content-Type pour le streaming vidéo
    if response_content_type:
        params["ResponseContentType"] = response_content_type
    
    # Générer l'URL
    url = client.generate_presigned_url(
        ClientMethod="get_object",
        Params=params,
        ExpiresIn=expiration_seconds,
    )
    
    return url


def generate_presigned_upload_url(
    object_key: str,
    expiration_seconds: int = 3600,
    content_type: str = "video/mp4",
) -> dict:
    """
    Génère une URL présignée pour upload direct depuis le client.
    
    Args:
        object_key: Chemin de destination dans le bucket
        expiration_seconds: Durée de validité
        content_type: Type MIME du fichier à uploader
    
    Returns:
        Dict avec l'URL et les headers requis
    """
    client = get_minio_client()
    
    url = client.generate_presigned_url(
        ClientMethod="put_object",
        Params={
            "Bucket": BUCKET_NAME,
            "Key": object_key,
            "ContentType": content_type,
        },
        ExpiresIn=expiration_seconds,
    )
    
    return {
        "upload_url": url,
        "method": "PUT",
        "headers": {
            "Content-Type": content_type,
        },
    }


def generate_multipart_upload_urls(
    object_key: str,
    num_parts: int,
    expiration_seconds: int = 3600,
) -> dict:
    """
    Génère des URLs présignées pour upload multipart (gros fichiers).
    Recommandé pour fichiers > 100MB.
    
    Args:
        object_key: Chemin de destination
        num_parts: Nombre de parties à uploader
        expiration_seconds: Durée de validité
    
    Returns:
        Dict avec upload_id et URLs pour chaque partie
    """
    client = get_minio_client()
    
    # Initier l'upload multipart
    response = client.create_multipart_upload(
        Bucket=BUCKET_NAME,
        Key=object_key,
        ContentType="video/mp4",
    )
    upload_id = response["UploadId"]
    
    # Générer une URL présignée pour chaque partie
    part_urls = []
    for part_number in range(1, num_parts + 1):
        url = client.generate_presigned_url(
            ClientMethod="upload_part",
            Params={
                "Bucket": BUCKET_NAME,
                "Key": object_key,
                "UploadId": upload_id,
                "PartNumber": part_number,
            },
            ExpiresIn=expiration_seconds,
        )
        part_urls.append({
            "part_number": part_number,
            "url": url,
        })
    
    return {
        "upload_id": upload_id,
        "object_key": object_key,
        "parts": part_urls,
        "complete_endpoint": f"/api/videos/complete-upload",  # Votre API
    }


# =============================================================================
# EXEMPLE D'API FLASK
# =============================================================================
"""
from flask import Flask, jsonify, request

app = Flask(__name__)

@app.route("/api/videos/<path:video_path>/stream-url", methods=["GET"])
def get_stream_url(video_path):
    '''Endpoint pour obtenir une URL de streaming.'''
    # Authentifier l'utilisateur ici...
    
    expiry = request.args.get("expiry", 3600, type=int)
    url = generate_presigned_url(
        video_path,
        expiration_seconds=min(expiry, 86400),  # Max 24h
        response_content_type="video/mp4",
    )
    
    return jsonify({
        "stream_url": url,
        "expires_at": (datetime.utcnow() + timedelta(seconds=expiry)).isoformat(),
    })

@app.route("/api/videos/upload-url", methods=["POST"])
def get_upload_url():
    '''Endpoint pour obtenir une URL d'upload.'''
    data = request.json
    filename = data.get("filename")
    file_size = data.get("file_size", 0)
    
    # Pour gros fichiers, utiliser multipart
    if file_size > 100 * 1024 * 1024:  # > 100MB
        num_parts = (file_size // (50 * 1024 * 1024)) + 1  # 50MB par partie
        return jsonify(generate_multipart_upload_urls(
            f"uploads/{filename}",
            num_parts=num_parts,
        ))
    
    return jsonify(generate_presigned_upload_url(
        f"uploads/{filename}",
        content_type=data.get("content_type", "video/mp4"),
    ))
"""


if __name__ == "__main__":
    # Exemple d'utilisation
    print("=== Génération d'URL de streaming ===")
    stream_url = generate_presigned_url(
        "movies/example-video.mp4",
        expiration_seconds=3600,
        response_content_type="video/mp4",
    )
    print(f"URL de streaming (valide 1h):\n{stream_url}\n")
    
    print("=== Génération d'URL d'upload ===")
    upload_info = generate_presigned_upload_url(
        "uploads/new-video.mp4",
        expiration_seconds=1800,
    )
    print(f"URL d'upload: {upload_info['upload_url'][:100]}...")
    print(f"Headers requis: {upload_info['headers']}")
