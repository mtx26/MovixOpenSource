"""Appareils et profil Ad Hoc par l'API App Store Connect.

refresh() réutilise le dernier profil « Movix OTA » s'il couvre exactement
les iPhone et iPad actifs du compte ; sinon en crée un nouveau et supprime
les anciens. Le profil retenu est écrit dans profile.mobileprovision, que
verification.py contrôle ensuite comme celui du secret IOS_OTA_PROFILE.

En ligne de commande, ajoute un appareil au compte :

    provisioning.py --udid UDID [--nom NOM]

Les journaux du workflow peuvent être publics : ni UDID ni nom d'appareil
n'y sont écrits.
"""
import argparse
import base64
import json
import os
import re
import time
import urllib.error
import urllib.request
from datetime import datetime, timedelta, timezone
from pathlib import Path

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature

from verification import APP_ID, BUNDLE, check, signed_profile

API = "https://api.appstoreconnect.apple.com/v1/"
PREFIX = "Movix OTA "
DEVICES = "devices?filter[platform]=IOS&limit=200"
CLASSES = {"IPHONE", "IPAD", "IPOD"}
UDID = re.compile(r"[0-9A-Fa-f]{40}|[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}")
NAME = re.compile(r"[\w .'’-]{1,50}")


def b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=")


class AppStoreConnect:
    def __init__(self, key_id, issuer, key_pem):
        self.key_id, self.issuer = key_id, issuer
        self.key = serialization.load_pem_private_key(key_pem, None)
        check(isinstance(self.key, ec.EllipticCurvePrivateKey) and self.key.curve.name == "secp256r1",
              "unexpected App Store Connect key")
        self.token, self.expires = None, 0

    def bearer(self):
        # Apple refuse les jetons de plus de 20 minutes.
        now = int(time.time())
        if now > self.expires - 60:
            header = b64url(json.dumps({"alg": "ES256", "kid": self.key_id, "typ": "JWT"}).encode())
            claims = b64url(json.dumps({"iss": self.issuer, "iat": now, "exp": now + 1200,
                                        "aud": "appstoreconnect-v1"}).encode())
            r, s = decode_dss_signature(self.key.sign(header + b"." + claims, ec.ECDSA(hashes.SHA256())))
            signature = b64url(r.to_bytes(32, "big") + s.to_bytes(32, "big"))
            self.token, self.expires = (header + b"." + claims + b"." + signature).decode(), now + 1200
        return self.token

    def call(self, method, path, body=None):
        url = path if path.startswith(API) else API + path
        request = urllib.request.Request(url, method=method, data=json.dumps(body).encode() if body else None, headers={
            "Authorization": "Bearer " + self.bearer(), "Content-Type": "application/json", "User-Agent": "Movix-OTA/1"})
        try:
            with urllib.request.urlopen(request, timeout=40) as response:
                data = response.read(32 * 1024 * 1024 + 1)
        except urllib.error.HTTPError as exc:
            try:
                detail = "; ".join(f"{e['code']} : {e['detail']}" for e in json.loads(exc.read(65536))["errors"])
            except (ValueError, KeyError, TypeError):
                detail = ""
            # Les messages d'Apple citent parfois l'UDID : masqué, comme dans le reste du journal.
            resource = url[len(API):].split("?")[0]
            raise RuntimeError(f"App Store Connect {method} {resource} : HTTP {exc.code} {UDID.sub('<UDID>', detail)}") from None
        check(len(data) <= 32 * 1024 * 1024, "App Store Connect response too large")
        return json.loads(data) if data else None

    def all(self, path):
        items, url = [], path
        while url:
            page = self.call("GET", url)
            items += page["data"]
            url = page.get("links", {}).get("next")
            check(not url or url.startswith(API), "unexpected App Store Connect pagination")
        return items


def register(api, devices, udid, name):
    check(UDID.fullmatch(udid), "invalid UDID")
    name = name.strip() or "iPhone " + udid[-6:]
    check(NAME.fullmatch(name), "invalid device name")
    known = next((d for d in devices if d["attributes"]["udid"].lower() == udid.lower()), None)
    if known is None:
        created = api.call("POST", "devices", {"data": {"type": "devices",
                                                        "attributes": {"name": name, "platform": "IOS", "udid": udid}}})
        devices.append(created["data"])
        print("appareil ajouté au compte Apple")
    elif known["attributes"]["status"] != "ENABLED":
        updated = api.call("PATCH", "devices/" + known["id"], {"data": {"type": "devices", "id": known["id"],
                                                                       "attributes": {"status": "ENABLED"}}})
        known.update(updated["data"])
        print("appareil réactivé sur le compte Apple")
    else:
        print("appareil déjà enregistré")


def reusable(info, cert, udids):
    """Le profil couvre exactement les appareils actifs, avec ce certificat, et n'expire pas bientôt."""
    now = datetime.now(timezone.utc).replace(tzinfo=None)
    # Un profil n'expire jamais après son certificat : près de cette date, inutile d'en recréer un.
    horizon = min(now + timedelta(days=14), x509.load_der_x509_certificate(cert).not_valid_after_utc.replace(tzinfo=None)
                  - timedelta(days=1))
    return (info["Entitlements"].get("application-identifier") == APP_ID and cert in info["DeveloperCertificates"]
            and {u.lower() for u in info.get("ProvisionedDevices", [])} == set(udids) and info["ExpirationDate"] > horizon)


def create(api, cert, device_ids):
    bundles = [b for b in api.all(f"bundleIds?filter[identifier]={BUNDLE}&limit=200") if b["attributes"]["identifier"] == BUNDLE]
    check(len(bundles) == 1, "App ID missing on the Apple account")
    certificates = [c for c in api.all("certificates?limit=200")
                    if base64.b64decode(c["attributes"]["certificateContent"]) == cert]
    check(len(certificates) == 1, "distribution certificate missing on the Apple account")
    name = PREFIX + datetime.now(timezone.utc).strftime("%Y%m%d %H%M%S")
    created = api.call("POST", "profiles", {"data": {
        "type": "profiles",
        "attributes": {"name": name, "profileType": "IOS_APP_ADHOC"},
        "relationships": {
            "bundleId": {"data": {"type": "bundleIds", "id": bundles[0]["id"]}},
            "certificates": {"data": [{"type": "certificates", "id": certificates[0]["id"]}]},
            "devices": {"data": [{"type": "devices", "id": i} for i in sorted(device_ids)]},
        },
    }})
    return base64.b64decode(created["data"]["attributes"]["profileContent"])


def connect(secrets):
    return AppStoreConnect(os.environ["ASC_KEY_ID"].strip(), os.environ["ASC_ISSUER_ID"].strip(),
                           (secrets / "asc-key.p8").read_bytes())


def refresh(secrets):
    api = connect(secrets)
    cert = (secrets / "distribution.cer").read_bytes()
    devices = api.all(DEVICES)
    active = {d["attributes"]["udid"].lower(): d["id"] for d in devices
              if d["attributes"]["status"] == "ENABLED" and d["attributes"]["deviceClass"] in CLASSES}
    check(active, "no enabled iPhone or iPad on the Apple account")

    ours = [p for p in api.all("profiles?filter[profileType]=IOS_APP_ADHOC&limit=200")
            if p["attributes"]["name"].startswith(PREFIX)]
    profile = None
    for candidate in sorted(ours, key=lambda p: p["attributes"]["name"], reverse=True):
        if candidate["attributes"]["profileState"] == "ACTIVE":
            content = base64.b64decode(candidate["attributes"]["profileContent"])
            if reusable(signed_profile(secrets, content), cert, active):
                profile = content
                print(f"profil Ad Hoc à jour : {len(active)} appareils")
                break
    if profile is None:
        profile = create(api, cert, active.values())
        print(f"profil Ad Hoc créé : {len(active)} appareils")
        # Supprimer un profil du compte ne bloque pas l'app déjà installée avec lui.
        for old in ours:
            api.call("DELETE", "profiles/" + old["id"])
    (secrets / "profile.mobileprovision").write_bytes(profile)


def main():
    parser = argparse.ArgumentParser(description="Ajoute un appareil au compte Apple.")
    parser.add_argument("--udid", required=True)
    parser.add_argument("--nom", default="")
    args = parser.parse_args()
    api = connect(Path(os.environ["OTA_SECRETS"]))
    register(api, api.all(DEVICES), args.udid, args.nom)


if __name__ == "__main__":
    main()
