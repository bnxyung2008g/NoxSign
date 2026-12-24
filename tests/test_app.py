# -*- coding: utf-8 -*-
import io
import os
import plistlib
import shutil
import sys
import time
import zipfile
from datetime import datetime, timedelta, timezone
from pathlib import Path
from urllib.parse import urlsplit

import pytest
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.hazmat.primitives.serialization import BestAvailableEncryption, NoEncryption, pkcs12
from cryptography.x509.oid import NameOID

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

import app as app_module  # noqa: E402
import signing  # noqa: E402


@pytest.fixture(autouse=True)
def isolated_config(tmp_path):
    old = dict(app_module.app.config)
    app_module.app.config.update(
        TESTING=True,
        OTA_DIR=str(tmp_path / "ota"),
        ZSIGN_DIR=str(tmp_path / "zsign"),
        PUBLIC_BASE_URL="https://firma.example.com",
        OTA_TTL_HOURS=24,
        OTA_MAX_ENTRIES=120,
        MAX_CONTENT_LENGTH=420 * 1024 * 1024,
    )
    yield
    app_module.app.config.clear()
    app_module.app.config.update(old)


@pytest.fixture()
def client():
    return app_module.app.test_client()


def make_cert(p12_password=b"secret", cert_expired=False, encryption=True):
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    subject = issuer = x509.Name(
        [
            x509.NameAttribute(NameOID.COMMON_NAME, "Test Developer"),
            x509.NameAttribute(NameOID.ORGANIZATION_NAME, "Test Team"),
        ]
    )
    now = datetime.now(timezone.utc)
    builder = (
        x509.CertificateBuilder()
        .subject_name(subject)
        .issuer_name(issuer)
        .public_key(key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - timedelta(days=30 if cert_expired else 1))
        .not_valid_after(now - timedelta(days=1) if cert_expired else now + timedelta(days=365))
        .add_extension(x509.BasicConstraints(ca=True, path_length=None), critical=True)
    )
    cert = builder.sign(key, hashes.SHA256())
    algorithm = BestAvailableEncryption(p12_password) if encryption else NoEncryption()
    return pkcs12.serialize_key_and_certificates(
        b"Test Cert", key, cert, None, algorithm
    )


def make_profile(
    app_identifier="TEAMID1234.com.example.app",
    expired=False,
    devices=("00008150-000123456789001A",),
):
    now = datetime.now(timezone.utc)
    plist = {
        "Name": "Test Profile",
        "UUID": "11111111-2222-3333-4444-555555555555",
        "TeamName": "Test Team",
        "TeamIdentifier": ["TEAMID1234"],
        "CreationDate": (now - timedelta(days=1)).replace(tzinfo=None),
        "ExpirationDate": (
            now - timedelta(days=2) if expired else now + timedelta(days=30)
        ).replace(tzinfo=None),
        "ProvisionedDevices": list(devices),
        "ProvisionsAllDevices": False,
        "Platform": ["iOS"],
        "Entitlements": {
            "application-identifier": app_identifier,
            "get-task-allow": True,
            "aps-environment": "development",
        },
    }
    return b"CMS-FAKE-HEADER" + plistlib.dumps(plist) + b"CMS-FAKE-TRAILER"


def make_ipa(bundle_id="com.example.app", title="Demo App", version="1.2.3"):
    plist = {
        "CFBundleIdentifier": bundle_id,
        "CFBundleDisplayName": title,
        "CFBundleName": title,
        "CFBundleShortVersionString": version,
        "CFBundleVersion": "45",
        "MinimumOSVersion": "15.0",
    }
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("Payload/Demo.app/Info.plist", plistlib.dumps(plist, fmt=plistlib.FMT_BINARY))
        zf.writestr("Payload/Demo.app/icon.png", b"\x89PNG\r\n\x1a\n" + b"0" * 64)
    return buf.getvalue()


def multipart_sign(client, password="secret", p12=None, profile=None, ipa=None, extra=None):
    p12 = p12 if p12 is not None else make_cert()
    profile = profile if profile is not None else make_profile()
    ipa = ipa if ipa is not None else make_ipa()
    data = {
        "password": password,
        "p12": (io.BytesIO(p12), "cert.p12"),
        "provision": (io.BytesIO(profile), "profile.mobileprovision"),
        "ipa": (io.BytesIO(ipa), "Demo.ipa"),
    }
    if extra:
        data.update(extra)
    return client.post("/api/sign", data=data, content_type="multipart/form-data")


def fake_zsign(args, zsign_dir, timeout=None):
    out_index = args.index("-o") + 1
    shutil.copyfile(args[-1], args[out_index])
    return 0, "signed", ""


# ------------------------------------------------------------------ tests


def test_health_and_index(client):
    res = client.get("/api/health")
    assert res.status_code == 200
    data = res.get_json()
    assert data["ok"] is True
    assert data["service"] == "noxsign"

    page = client.get("/")
    assert page.status_code == 200
    html = page.get_data(as_text=True)
    assert "NoxSign" in html
    assert "https://t.me/projectbnxyung7" in html
    assert "https://discord.gg/projectbnxyung7" in html
    assert "https://www.youtube.com/@bnxyung7" in html
    assert "wa.me" not in html
    assert "Contenido" in html or "Certificado" in html
    assert "Content-Security-Policy" in page.headers


def test_inspect_valid(client):
    res = client.post(
        "/api/inspect",
        data={
            "password": "secret",
            "p12": (io.BytesIO(make_cert()), "cert.p12"),
            "provision": (io.BytesIO(make_profile()), "profile.mobileprovision"),
        },
        content_type="multipart/form-data",
    )
    assert res.status_code == 200
    data = res.get_json()
    assert data["success"] is True
    assert data["ready"] is True
    assert data["blockers"] == []
    assert data["warnings"] == []
    assert data["certificate"]["commonName"] == "Test Developer"
    assert data["certificate"]["valid"] is True
    assert data["provision"]["teamName"] == "Test Team"
    assert data["provision"]["teamId"] == "TEAMID1234"
    assert data["provision"]["deviceCount"] == 1
    assert data["provision"]["applicationIdentifier"] == "TEAMID1234.com.example.app"


def test_inspect_wrong_password(client):
    res = client.post(
        "/api/inspect",
        data={
            "password": "wrong",
            "p12": (io.BytesIO(make_cert()), "cert.p12"),
            "provision": (io.BytesIO(make_profile()), "profile.mobileprovision"),
        },
        content_type="multipart/form-data",
    )
    assert res.status_code == 400
    data = res.get_json()
    assert data["success"] is False
    assert "Contraseña" in data["error"]


def test_inspect_unencrypted_p12(client):
    res = client.post(
        "/api/inspect",
        data={
            "password": "",
            "p12": (io.BytesIO(make_cert(encryption=False)), "cert.p12"),
            "provision": (io.BytesIO(make_profile()), "profile.mobileprovision"),
        },
        content_type="multipart/form-data",
    )
    assert res.status_code == 200
    assert res.get_json()["ready"] is True


def test_inspect_expired_profile_is_blocked(client):
    res = client.post(
        "/api/inspect",
        data={
            "password": "secret",
            "p12": (io.BytesIO(make_cert()), "cert.p12"),
            "provision": (io.BytesIO(make_profile(expired=True)), "profile.mobileprovision"),
        },
        content_type="multipart/form-data",
    )
    assert res.status_code == 200
    data = res.get_json()
    assert data["ready"] is False
    assert any("vencido" in b.lower() for b in data["blockers"])


def test_inspect_wildcard_profile_warns(client):
    res = client.post(
        "/api/inspect",
        data={
            "password": "secret",
            "p12": (io.BytesIO(make_cert()), "cert.p12"),
            "provision": (io.BytesIO(make_profile(app_identifier="TEAMID1234.*")), "p.mobileprovision"),
        },
        content_type="multipart/form-data",
    )
    data = res.get_json()
    assert res.status_code == 200
    assert data["ready"] is True
    assert any("comodín" in w.lower() for w in data["warnings"])


def test_inspect_rejects_garbage_files(client):
    res = client.post(
        "/api/inspect",
        data={
            "password": "secret",
            "p12": (io.BytesIO(b"not a p12"), "cert.p12"),
            "provision": (io.BytesIO(b"not a profile"), "profile.mobileprovision"),
        },
        content_type="multipart/form-data",
    )
    assert res.status_code == 400
    assert res.get_json()["success"] is False


def test_sign_flow_and_ota_serving(client, monkeypatch):
    monkeypatch.setattr(signing, "run_zsign", fake_zsign)
    res = multipart_sign(client)
    assert res.status_code == 200, res.get_data(as_text=True)
    data = res.get_json()
    assert data["success"] is True
    assert data["app"]["title"] == "Demo App"
    assert data["app"]["bundleId"] == "com.example.app"
    assert data["app"]["version"] == "1.2.3"
    assert data["warnings"] == []
    assert data["fileName"] == "Demo-signed.ipa"
    assert data["size"] > 0
    assert data["installUrl"].startswith("itms-services://?action=download-manifest&url=")
    assert "%2Fota%2F" in data["installUrl"]

    manifest_path = urlsplit(data["manifestUrl"]).path
    manifest_res = client.get(manifest_path)
    assert manifest_res.status_code == 200
    assert manifest_res.headers["Cache-Control"] == "no-store"
    manifest = plistlib.loads(manifest_res.data)
    item = manifest["items"][0]
    assert item["metadata"]["bundle-identifier"] == "com.example.app"
    assert item["metadata"]["title"] == "Demo App"
    assert item["metadata"]["kind"] == "software"
    asset_urls = [a["url"] for a in item["assets"]]
    assert data["ipaUrl"] in asset_urls
    assert data["iconUrl"] in asset_urls

    ipa_res = client.get(urlsplit(data["ipaUrl"]).path)
    assert ipa_res.status_code == 200
    assert ipa_res.data[:2] == b"PK"
    range_res = client.get(urlsplit(data["ipaUrl"]).path, headers={"Range": "bytes=0-1"})
    assert range_res.status_code == 206
    assert range_res.data == b"PK"

    icon_res = client.get(urlsplit(data["iconUrl"]).path)
    assert icon_res.status_code == 200
    assert icon_res.mimetype == "image/png"


def test_sign_with_advanced_options_and_mismatch_warning(client, monkeypatch):
    monkeypatch.setattr(signing, "run_zsign", fake_zsign)
    res = multipart_sign(
        client,
        profile=make_profile(app_identifier="TEAMID1234.com.other.app"),
        extra={
            "bundleId": "com.example.app",
            "bundleName": "Mi App",
            "bundleVersion": "9.9.9",
            "minVersion": "16.0",
        },
    )
    assert res.status_code == 200, res.get_data(as_text=True)
    data = res.get_json()
    assert data["success"] is True
    assert data["app"]["title"] == "Mi App"
    assert data["app"]["version"] == "9.9.9"
    assert data["app"]["minOs"] == "15.0"
    assert any("no coincide" in w or "com.other.app" in w for w in data["warnings"])


def test_sign_rejects_invalid_bundle_id(client, monkeypatch):
    monkeypatch.setattr(signing, "run_zsign", fake_zsign)
    res = multipart_sign(client, extra={"bundleId": "bad bundle id!"})
    assert res.status_code == 400
    assert "Bundle ID" in res.get_json()["error"]


def test_sign_requires_files(client):
    res = client.post("/api/sign", data={}, content_type="multipart/form-data")
    assert res.status_code == 400
    assert res.get_json()["success"] is False


def test_sign_rejects_wrong_extension(client):
    res = client.post(
        "/api/sign",
        data={
            "password": "secret",
            "p12": (io.BytesIO(make_cert()), "cert.p12"),
            "provision": (io.BytesIO(make_profile()), "profile.mobileprovision"),
            "ipa": (io.BytesIO(make_ipa()), "Demo.zip"),
        },
        content_type="multipart/form-data",
    )
    assert res.status_code == 400
    assert ".ipa" in res.get_json()["error"]


def test_sign_rejects_invalid_ipa(client):
    res = multipart_sign(client, ipa=b"not a zip")
    assert res.status_code == 400
    assert "IPA" in res.get_json()["error"]


def test_ota_unknown_and_traversal(client):
    assert client.get("/ota/unknown/manifest.plist").status_code == 404
    assert client.get("/ota/" + "a" * 24 + "/app.ipa").status_code == 404
    assert client.get("/ota/..%2F..%2Fetc/manifest.plist").status_code == 404


def test_gc_ota_ttl_and_overflow(tmp_path):
    ota = tmp_path / "ota"
    now = time.time()
    dirs = {}
    for name, age in (("old", 7200), ("mid", 3600), ("new", 10)):
        path = ota / name
        path.mkdir(parents=True)
        (path / "file").write_text(name)
        os.utime(path, (now - age, now - age))
        dirs[name] = path
    signing.gc_ota(str(ota), ttl_seconds=4000, max_entries=10)
    assert not dirs["old"].exists()
    assert dirs["mid"].exists()
    assert dirs["new"].exists()

    signing.gc_ota(str(ota), ttl_seconds=4000, max_entries=1)
    assert dirs["new"].exists()
    assert not dirs["mid"].exists()


def test_safe_signed_name():
    assert signing.safe_signed_name("My App (v2).ipa") == "My App v2-signed.ipa"
    assert signing.safe_signed_name("../../evil.ipa") == "evil-signed.ipa"
    assert signing.safe_signed_name("").endswith("-signed.ipa")


def test_upload_limit_returns_json_413(client):
    old = app_module.app.config["MAX_CONTENT_LENGTH"]
    app_module.app.config["MAX_CONTENT_LENGTH"] = 1024
    try:
        res = multipart_sign(client, p12=b"x" * 4096)
        assert res.status_code == 413
        assert res.get_json()["success"] is False
    finally:
        app_module.app.config["MAX_CONTENT_LENGTH"] = old


def test_health_reports_metadata(client):
    data = client.get("/api/health").get_json()
    assert data["version"]
    assert data["otaTtlHours"] == 24
    assert data["zsignPlatform"] in {"override", "unsupported", "linux", "linux_arm", "macos"}


def test_security_headers_present(client):
    api_res = client.get("/api/health")
    page_res = client.get("/")
    for res in (api_res, page_res):
        assert res.headers["X-Content-Type-Options"] == "nosniff"
        assert res.headers["X-Frame-Options"] == "DENY"
        assert res.headers["Referrer-Policy"] == "strict-origin-when-cross-origin"
        assert "camera=()" in res.headers["Permissions-Policy"]
    csp = page_res.headers["Content-Security-Policy"]
    assert "default-src 'self'" in csp
    assert "frame-ancestors 'none'" in csp


def test_inspect_requires_files(client):
    res = client.post("/api/inspect", data={}, content_type="multipart/form-data")
    assert res.status_code == 400
    assert "Falta el archivo" in res.get_json()["error"]


def test_inspect_rejects_oversized_password(client):
    res = client.post(
        "/api/inspect",
        data={
            "password": "x" * 300,
            "p12": (io.BytesIO(make_cert()), "cert.p12"),
            "provision": (io.BytesIO(make_profile()), "profile.mobileprovision"),
        },
        content_type="multipart/form-data",
    )
    assert res.status_code == 400
    assert "contraseña" in res.get_json()["error"].lower()


def test_sign_requires_expected_extensions(client):
    p12_res = client.post(
        "/api/sign",
        data={
            "password": "secret",
            "p12": (io.BytesIO(make_cert()), "cert.txt"),
            "provision": (io.BytesIO(make_profile()), "profile.mobileprovision"),
            "ipa": (io.BytesIO(make_ipa()), "Demo.ipa"),
        },
        content_type="multipart/form-data",
    )
    assert p12_res.status_code == 400
    assert ".p12" in p12_res.get_json()["error"]

    profile_res = client.post(
        "/api/sign",
        data={
            "password": "secret",
            "p12": (io.BytesIO(make_cert()), "cert.p12"),
            "provision": (io.BytesIO(make_profile()), "profile.plist"),
            "ipa": (io.BytesIO(make_ipa()), "Demo.ipa"),
        },
        content_type="multipart/form-data",
    )
    assert profile_res.status_code == 400
    assert ".mobileprovision" in profile_res.get_json()["error"]


def test_sign_rejects_empty_ipa(client, monkeypatch):
    monkeypatch.setattr(signing, "run_zsign", fake_zsign)
    res = multipart_sign(client, ipa=b"")
    assert res.status_code == 400
    assert "vacía" in res.get_json()["error"]


def test_ota_rejects_malformed_tokens(client):
    assert client.get("/ota/short/manifest.plist").status_code == 404
    assert client.get("/ota/" + "a" * 80 + "/app.ipa").status_code == 404
    assert client.get("/ota/bad.token.1234567890/app.ipa").status_code == 404


def test_parse_profile_rejects_garbage():
    with pytest.raises(signing.SigningError):
        signing.parse_profile(b"no es un perfil")
    with pytest.raises(signing.SigningError):
        signing.parse_profile(b"<?xml version='1.0'?><plist><array/></plist>")


def test_compatibility_warnings():
    ipa_info = {"bundleId": "com.example.app"}
    matching = {"applicationIdentifier": "TEAMID1234.com.example.app"}
    wildcard = {"applicationIdentifier": "TEAMID1234.*"}
    mismatch = {"applicationIdentifier": "TEAMID1234.com.other.app"}
    assert signing.compatibility_warnings(ipa_info, matching) == []
    assert signing.compatibility_warnings(ipa_info, wildcard) == []
    warnings = signing.compatibility_warnings(ipa_info, mismatch)
    assert len(warnings) == 1
    assert "com.other.app" in warnings[0]


def test_concretize_wildcard_entitlements_preserves_keys():
    entitlements = {
        "application-identifier": "TEAMID1234.*",
        "com.apple.application-identifier": "TEAMID1234.*",
        "keychain-access-groups": ["TEAMID1234.*", "TEAMID1234.shared"],
        "get-task-allow": True,
        "aps-environment": "production",
        "com.apple.developer.siri": True,
    }
    concrete, changed = signing.concretize_entitlements(entitlements, "com.apple.mobile.MobileHouseArrest", "TEAMID1234")
    assert changed is True
    assert concrete["application-identifier"] == "TEAMID1234.com.apple.mobile.MobileHouseArrest"
    assert concrete["com.apple.application-identifier"] == "TEAMID1234.com.apple.mobile.MobileHouseArrest"
    assert concrete["keychain-access-groups"] == [
        "TEAMID1234.com.apple.mobile.MobileHouseArrest",
        "TEAMID1234.shared",
    ]
    assert concrete["get-task-allow"] is True
    assert concrete["aps-environment"] == "production"
    assert concrete["com.apple.developer.siri"] is True
    assert entitlements["application-identifier"] == "TEAMID1234.*"


def test_concretize_explicit_entitlements_unchanged():
    entitlements = {"application-identifier": "TEAMID1234.com.example.app"}
    concrete, changed = signing.concretize_entitlements(entitlements, "com.example.app", "TEAMID1234")
    assert changed is False
    assert concrete == entitlements


def test_ensure_embedded_profile_adds_profile_when_missing(tmp_path):
    ipa = tmp_path / "app.ipa"
    ipa.write_bytes(make_ipa())
    profile = make_profile(app_identifier="TEAMID1234.*")
    assert signing.ensure_embedded_profile(str(ipa), profile) is True
    with zipfile.ZipFile(ipa) as zf:
        assert zf.read("Payload/Demo.app/embedded.mobileprovision") == profile
    assert signing.ensure_embedded_profile(str(ipa), profile) is False


def test_sign_wildcard_profile_passes_concrete_entitlements(client, monkeypatch):
    seen = {}

    def capture_zsign(args, zsign_dir, timeout=None):
        if "-e" in args:
            ent_path = args[args.index("-e") + 1]
            with open(ent_path, "rb") as handle:
                seen["entitlements"] = plistlib.loads(handle.read())
            seen["args"] = list(args)
        out_index = args.index("-o") + 1
        shutil.copyfile(args[-1], args[out_index])
        return 0, "signed", ""

    monkeypatch.setattr(signing, "run_zsign", capture_zsign)
    res = multipart_sign(
        client,
        profile=make_profile(app_identifier="TEAMID1234.*"),
        extra={"bundleId": "com.apple.mobile.MobileHouseArrest"},
    )
    assert res.status_code == 200, res.get_data(as_text=True)
    data = res.get_json()
    assert data["success"] is True
    ent = seen["entitlements"]
    assert ent["application-identifier"] == "TEAMID1234.com.apple.mobile.MobileHouseArrest"
    assert ent["get-task-allow"] is True
    assert ent["aps-environment"] == "development"
    assert any("TEAMID1234.com.apple.mobile.MobileHouseArrest" in w for w in data["warnings"])


def test_read_ipa_info_errors(tmp_path):
    missing_payload = tmp_path / "missing.ipa"
    with zipfile.ZipFile(missing_payload, "w") as zf:
        zf.writestr("readme.txt", "hola")
    with pytest.raises(signing.SigningError) as excinfo:
        signing.read_ipa_info(str(missing_payload))
    assert "Payload" in str(excinfo.value)

    bad_zip = tmp_path / "bad.ipa"
    bad_zip.write_bytes(b"not a zip")
    with pytest.raises(signing.SigningError) as excinfo:
        signing.read_ipa_info(str(bad_zip))
    assert "IPA" in str(excinfo.value) or "ZIP" in str(excinfo.value)


def test_publish_ota_writes_manifest_and_icon(tmp_path):
    ota_dir = tmp_path / "ota"
    ota_dir.mkdir()
    ipa = tmp_path / "signed.ipa"
    ipa.write_bytes(b"PK" + b"0" * 128)
    icon = b"\x89PNG\r\n\x1a\n" + b"1" * 32
    published = signing.publish_ota(
        str(ota_dir),
        str(ipa),
        {
            "title": "Demo",
            "bundleId": "com.example.app",
            "version": "1.0.0",
            "icon": icon,
        },
        "https://firma.example.com/",
    )
    entry = ota_dir / published["oid"]
    assert (entry / "app.ipa").read_bytes().startswith(b"PK")
    assert (entry / "icon.png").read_bytes() == icon
    manifest = plistlib.loads((entry / "manifest.plist").read_bytes())
    item = manifest["items"][0]
    assert item["metadata"]["bundle-identifier"] == "com.example.app"
    assert item["metadata"]["title"] == "Demo"
    assert published["installUrl"].startswith("itms-services://?action=download-manifest&url=")
    assert published["iconUrl"] == f"https://firma.example.com/ota/{published['oid']}/icon.png"
    assert published["size"] == 130
