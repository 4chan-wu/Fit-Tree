"""Index private Supabase wardrobe images once, or poll from an AI server."""
import argparse
from io import BytesIO
import json
import os
from pathlib import Path
import time
from urllib.parse import quote, urlparse

import psycopg2
from dotenv import load_dotenv

MODEL = "openai/clip-vit-base-patch32"
REVISION = "3d74acf9a28c67741b2f4f2ea7635f0aaf6f0268"
OCCASIONS = {"work": "office business attire", "school": "college campus outfit",
             "date": "romantic dinner date outfit", "walk": "casual outdoor streetwear",
             "auto": "versatile everyday outfit"}
STYLES = {"clean": "polished minimalist", "relaxed": "comfortable loose fit",
          "bold": "bold colorful statement", "auto": "well coordinated"}
PROMPTS = {f"{event}.{style}": f"a fashion photo of a {look} {occasion}"
           for event, occasion in OCCASIONS.items() for style, look in STYLES.items()}


def normalize(features):
    import torch
    vectors = torch.nn.functional.normalize(features.float(), dim=-1)
    if vectors.shape[1] != 512 or not torch.isfinite(vectors).all() or (vectors.norm(dim=1) < .99).any():
        raise ValueError("Invalid CLIP embedding")
    return [json.dumps(row) for row in vectors.cpu().tolist()]


class Encoder:
    def __init__(self):
        import torch
        from huggingface_hub import snapshot_download
        from transformers import CLIPModel, CLIPProcessor
        self.device = "cuda" if torch.cuda.is_available() else "cpu"
        path = snapshot_download(MODEL, revision=REVISION, allow_patterns=["*.json", "*.txt", "pytorch_model.bin"])
        self.processor = CLIPProcessor.from_pretrained(path)
        self.model = CLIPModel.from_pretrained(path).to(self.device).eval()

    def prompts(self):
        import torch
        batch = self.processor(text=list(PROMPTS.values()), padding=True, return_tensors="pt")
        with torch.inference_mode():
            return normalize(self.model.get_text_features(**batch.to(self.device)))

    def photo(self, data):
        import torch
        from PIL import Image, ImageOps
        with Image.open(data) as raw:
            if raw.width * raw.height > 50_000_000:
                raise ValueError("Image exceeds pixel limit")
            image = ImageOps.exif_transpose(raw).convert("RGBA")
            canvas = Image.new("RGB", image.size, "white")
            canvas.paste(image, mask=image.getchannel("A"))
            batch = self.processor(images=canvas, return_tensors="pt")
        with torch.inference_mode():
            return normalize(self.model.get_image_features(**batch.to(self.device)))[0]


def download(path):
    import requests

    if any(part in ("", ".", "..") for part in path.split("/")):
        raise ValueError("Invalid storage path")
    base = os.environ["SUPABASE_URL"].rstrip("/")
    key = os.environ["SUPABASE_SERVICE_ROLE_KEY"]
    headers = {"apikey": key, "Authorization": "Bearer " + key}
    url = base + "/storage/v1/object/authenticated/clothing-images/" + quote(path, safe="/")
    data = BytesIO()
    with requests.get(url, headers=headers, stream=True, timeout=20, allow_redirects=False) as response:
        if response.status_code != 200:
            raise RuntimeError("Storage read failed")
        for chunk in response.iter_content(65536):
            if data.tell() + len(chunk) > 20 * 1024 * 1024:
                raise ValueError("Image exceeds byte limit")
            data.write(chunk)
    data.seek(0)
    return data


PENDING = """SELECT s.clothing_id, s.object_id, s.object_updated_at, s.path
    FROM fitcommit_private.clip_sources s
    LEFT JOIN fitcommit_private.closet_clip e USING (clothing_id, object_id, object_updated_at)
    WHERE e.clothing_id IS NULL"""


def missing_prompts(cur):
    cur.execute("SELECT label FROM fitcommit_private.clip_prompts")
    return set(PROMPTS).difference(row[0] for row in cur.fetchall())


def has_work(db):
    with db.cursor() as cur:
        if missing_prompts(cur):
            return True
        cur.execute(PENDING + " LIMIT 1")
        return cur.fetchone() is not None


def sync(db, encoder):
    with db.cursor() as cur:
        if missing_prompts(cur):
            cur.executemany("""INSERT INTO fitcommit_private.clip_prompts(label, embedding)
                VALUES (%s, %s) ON CONFLICT (label) DO UPDATE SET embedding = excluded.embedding""",
                list(zip(PROMPTS, encoder.prompts())))
        cur.execute(PENDING + " ORDER BY s.clothing_id")
        pending = cur.fetchall()
        saved = failed = 0
        for clothing, obj, updated, path in pending:
            try:
                with download(path) as data:
                    vector = encoder.photo(data)
                # Do not publish obsolete results if the photo changed during inference.
                cur.execute("""INSERT INTO fitcommit_private.closet_clip
                        (clothing_id, object_id, object_updated_at, embedding)
                    SELECT clothing_id, object_id, object_updated_at, %s::extensions.vector
                    FROM fitcommit_private.clip_sources
                    WHERE clothing_id = %s AND object_id = %s AND object_updated_at = %s
                    ON CONFLICT (clothing_id) DO UPDATE SET
                        object_id = excluded.object_id, object_updated_at = excluded.object_updated_at,
                        embedding = excluded.embedding, embedded_at = now()""", (vector, clothing, obj, updated))
                saved += cur.rowcount
            except (OSError, ValueError, RuntimeError) as error:
                print("Photo skipped:", type(error).__name__, flush=True)
                failed += 1
        print(f"pending={len(pending)} indexed={saved} failed={failed}", flush=True)
        return failed


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--interval", type=int, help="Seconds between scans, omit to run once")
    parser.add_argument("--check", action="store_true", help="Print true if indexing is needed, otherwise false")
    args = parser.parse_args()
    if args.interval is not None and args.interval < 30:
        parser.error("Use a polling interval of at least 30 seconds")
    load_dotenv(Path(__file__).resolve().parents[1] / "Backend" / ".env")
    if args.check:
        db = psycopg2.connect(os.environ["DATABASE_URL"], sslmode="require", connect_timeout=10)
        try:
            db.set_session(readonly=True)
            print("true" if has_work(db) else "false")
        finally:
            db.close()
        return 0
    url = urlparse(os.environ["SUPABASE_URL"])
    if url.scheme != "https" or not url.hostname or not url.hostname.endswith(".supabase.co"):
        raise ValueError("Expected HTTPS Supabase project URL")
    encoder = Encoder()
    while True:
        db = psycopg2.connect(os.environ["DATABASE_URL"], sslmode="require", connect_timeout=10)
        db.autocommit = True
        try:
            failed = sync(db, encoder)
        finally:
            db.close()
        if not args.interval:
            return int(failed > 0)
        time.sleep(args.interval)


if __name__ == "__main__":
    raise SystemExit(main())
