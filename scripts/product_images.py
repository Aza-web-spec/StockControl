"""Generate 30 fictional product illustrations and optionally upload to Supabase Storage.

Set SUPABASE_URL and SUPABASE_ANON_KEY. `--upload` signs in with a normal
warehouse/manager account and uses only the public anon key plus that user's JWT.
"""
import argparse
import getpass
import json
import os
from pathlib import Path
import urllib.error
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "product_images"
COLORS = ["#176b5b", "#4677a8", "#ba7b24", "#9b5261", "#6458a6", "#488376"]


def svg_for(index: int) -> str:
    color = COLORS[(index - 1) % len(COLORS)]
    label = f"SC-{index:03d}"
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 480 360">'
            f'<rect width="480" height="360" rx="28" fill="#f1f5f3"/>'
            f'<circle cx="240" cy="152" r="88" fill="{color}" opacity=".12"/>'
            f'<path d="M176 188h128l-15-75h-98z" fill="{color}"/>'
            f'<path d="M193 113v-23h94v23" fill="none" stroke="{color}" stroke-width="12" stroke-linecap="round"/>'
            f'<rect x="190" y="143" width="100" height="25" rx="5" fill="#fff" opacity=".9"/>'
            f'<text x="240" y="160" text-anchor="middle" font-family="Arial" font-size="15" fill="{color}">{label}</text>'
            f'<text x="240" y="308" text-anchor="middle" font-family="Arial" font-size="18" fill="#32413c">StockControl catalogue</text>'
            f'</svg>')


def request(url: str, token: str, body: bytes | None = None, content_type: str = "application/json"):
    req = urllib.request.Request(url, data=body, method="POST" if "token" in url else "PUT")
    req.add_header("apikey", os.environ["SUPABASE_ANON_KEY"])
    req.add_header("Authorization", f"Bearer {token}")
    req.add_header("Content-Type", content_type)
    with urllib.request.urlopen(req) as response:
        return response.read()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--upload", action="store_true", help="also upload all images to the private product-images bucket")
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    files = []
    for i in range(1, 31):
        path = OUT / f"SC-{i:03d}.svg"
        path.write_text(svg_for(i), encoding="utf-8")
        files.append(path)
    print(f"Generated {len(files)} images in {OUT}")
    if not args.upload:
        return
    base = os.environ["SUPABASE_URL"].rstrip("/")
    anon = os.environ["SUPABASE_ANON_KEY"]
    email = input("Supabase account email: ")
    password = getpass.getpass("Password (not saved): ")
    payload = json.dumps({"email": email, "password": password}).encode()
    req = urllib.request.Request(f"{base}/auth/v1/token?grant_type=password", data=payload, method="POST")
    req.add_header("apikey", anon)
    req.add_header("Content-Type", "application/json")
    with urllib.request.urlopen(req) as response:
        token = json.loads(response.read())["access_token"]
    for path in files:
        name = f"products/{path.name}"
        url = f"{base}/storage/v1/object/product-images/{name}"
        req = urllib.request.Request(url, data=path.read_bytes(), method="POST")
        req.add_header("apikey", anon)
        req.add_header("Authorization", f"Bearer {token}")
        req.add_header("Content-Type", "image/svg+xml")
        req.add_header("x-upsert", "true")
        with urllib.request.urlopen(req):
            print(f"Uploaded {name}")


if __name__ == "__main__":
    main()
