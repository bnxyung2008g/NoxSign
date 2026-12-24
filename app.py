# -*- coding: utf-8 -*-
"""NoxSign — firmador e instalador básico de IPA (Flask)."""

from __future__ import annotations

import os
import shutil
import tempfile
import threading

from flask import Flask, abort, jsonify, request, send_file, send_from_directory
from werkzeug.exceptions import RequestEntityTooLarge
from werkzeug.middleware.proxy_fix import ProxyFix

import signing

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
VERSION = "2.0.0"


def _env_int(name: str, default: int) -> int:
    try:
        return int(os.environ.get(name, str(default)))
    except ValueError:
        return default


app = Flask(__name__, static_folder=os.path.join(BASE_DIR, "static"), static_url_path="/static")
app.config.update(
    MAX_CONTENT_LENGTH=_env_int("MAX_UPLOAD_MB", 420) * 1024 * 1024,
    OTA_DIR=os.environ.get("OTA_DIR") or os.path.join(BASE_DIR, "ota_store"),
    ZSIGN_DIR=os.environ.get("ZSIGN_DIR") or os.path.join(BASE_DIR, "zsign-bin"),
    OTA_TTL_HOURS=_env_int("OTA_TTL_HOURS", 24),
    OTA_MAX_ENTRIES=_env_int("OTA_MAX_ENTRIES", 120),
    PUBLIC_BASE_URL=(os.environ.get("PUBLIC_BASE_URL") or "").strip(),
    SIGN_SLOTS=_env_int("SIGN_SLOTS", 2),
    INSPECT_SLOTS=_env_int("INSPECT_SLOTS", 4),
)
app.wsgi_app = ProxyFix(app.wsgi_app, x_for=1, x_proto=1, x_host=1)

SIGN_SLOTS = threading.BoundedSemaphore(app.config["SIGN_SLOTS"])
INSPECT_SLOTS = threading.BoundedSemaphore(app.config["INSPECT_SLOTS"])

MAX_CREDENTIAL_BYTES = 8 * 1024 * 1024


def _base_url() -> str:
    configured = (app.config.get("PUBLIC_BASE_URL") or "").strip()
    if configured:
        return configured.rstrip("/")
    return request.host_url.rstrip("/")


def _error(message: str, status: int = 400, **extra):
    payload = {"success": False, "error": message}
    payload.update(extra)
    return jsonify(payload), status


def _read_limited(file_storage, limit: int, label: str) -> bytes:
    if file_storage is None:
        raise signing.SigningError(f"Falta el archivo {label}.")
    data = file_storage.read(limit + 1)
    if not data:
        raise signing.SigningError(f"El archivo {label} está vacío.")
    if len(data) > limit:
        raise signing.SigningError(f"El archivo {label} es demasiado grande.")
    return data


@app.after_request
def _security_headers(response):
    response.headers.setdefault("X-Content-Type-Options", "nosniff")
    response.headers.setdefault("Referrer-Policy", "strict-origin-when-cross-origin")
    response.headers.setdefault("X-Frame-Options", "DENY")
    response.headers.setdefault(
        "Permissions-Policy",
        "camera=(), microphone=(), geolocation=(), payment=()",
    )
    if response.mimetype == "text/html":
        response.headers.setdefault(
            "Content-Security-Policy",
            "default-src 'self'; img-src 'self' data:; style-src 'self' 'unsafe-inline'; "
            "script-src 'self'; connect-src 'self'; font-src 'self'; base-uri 'none'; "
            "form-action 'self'; frame-ancestors 'none'",
        )
    return response


@app.errorhandler(RequestEntityTooLarge)
def _too_large(_exc):
    if request.path.startswith("/api/"):
        limit_mb = app.config["MAX_CONTENT_LENGTH"] // (1024 * 1024)
        return _error(f"El archivo supera el límite de {limit_mb} MB.", 413)
    abort(413)


@app.route("/")
def index():
    response = send_from_directory(app.static_folder, "index.html")
    response.headers["Cache-Control"] = "no-cache"
    return response


@app.route("/api/health")
def health():
    return jsonify(
        {
            "ok": True,
            "service": "noxsign",
            "version": VERSION,
            "zsignPlatform": signing._platform_key() or ("override" if os.environ.get("ZSIGN_PATH") else "unsupported"),
            "otaTtlHours": app.config["OTA_TTL_HOURS"],
        }
    )


@app.route("/api/inspect", methods=["POST"])
def api_inspect():
    if not INSPECT_SLOTS.acquire(blocking=False):
        response, status = _error("El servidor está ocupado analizando otro certificado. Intenta en unos segundos.", 503)
        response.headers["Retry-After"] = "5"
        return response, status
    try:
        p12_data = _read_limited(request.files.get("p12"), MAX_CREDENTIAL_BYTES, ".p12 / .pfx")
        profile_data = _read_limited(request.files.get("provision"), MAX_CREDENTIAL_BYTES, ".mobileprovision")
        password = request.form.get("password") or ""
        if len(password) > 256:
            return _error("La contraseña es demasiado larga.")
        report = signing.inspect_credentials(p12_data, password, profile_data)
        return jsonify({"success": True, **report})
    except signing.SigningError as exc:
        return _error(str(exc), 400)
    except RequestEntityTooLarge:
        raise
    except Exception:  # noqa: BLE001
        app.logger.exception("Error inesperado en /api/inspect")
        return _error("No se pudo analizar el certificado. Verifica los archivos e intenta de nuevo.", 500)
    finally:
        INSPECT_SLOTS.release()


@app.route("/api/sign", methods=["POST"])
def api_sign():
    if not SIGN_SLOTS.acquire(blocking=False):
        response, status = _error("Hay otra firma en curso. Espera un momento e intenta de nuevo.", 503)
        response.headers["Retry-After"] = "15"
        return response, status

    work_dir = tempfile.mkdtemp(prefix="noxsign-")
    try:
        p12_file = request.files.get("p12")
        provision_file = request.files.get("provision")
        ipa_file = request.files.get("ipa")
        if p12_file is None:
            return _error("Falta el certificado .p12 / .pfx.")
        if provision_file is None:
            return _error("Falta el archivo .mobileprovision.")
        if ipa_file is None:
            return _error("Falta la IPA a firmar.")

        password = request.form.get("password") or ""
        if len(password) > 256:
            return _error("La contraseña es demasiado larga.")

        p12_path = os.path.join(work_dir, "cert.p12")
        profile_path = os.path.join(work_dir, "profile.mobileprovision")
        ipa_path = os.path.join(work_dir, "input.ipa")

        if not (p12_file.filename or "").lower().endswith((".p12", ".pfx")):
            return _error("El certificado debe ser un archivo .p12 o .pfx.")
        if not (provision_file.filename or "").lower().endswith(".mobileprovision"):
            return _error("El perfil debe ser un archivo .mobileprovision.")
        if not (ipa_file.filename or "").lower().endswith(".ipa"):
            return _error("El archivo a firmar debe tener extensión .ipa.")

        p12_file.save(p12_path)
        provision_file.save(profile_path)
        ipa_file.save(ipa_path)

        if os.path.getsize(p12_path) > MAX_CREDENTIAL_BYTES or os.path.getsize(profile_path) > MAX_CREDENTIAL_BYTES:
            return _error("El certificado o el perfil superan el tamaño permitido.")
        if os.path.getsize(ipa_path) == 0:
            return _error("La IPA está vacía.")

        options = {
            "bundleId": request.form.get("bundleId") or "",
            "bundleName": request.form.get("bundleName") or "",
            "bundleVersion": request.form.get("bundleVersion") or "",
            "minVersion": request.form.get("minVersion") or "",
            "dylibFile": request.files.get("dylib"),
        }

        out_path, info, warnings = signing.sign_ipa(
            ipa_path=ipa_path,
            p12_path=p12_path,
            profile_path=profile_path,
            password=password,
            options=options,
            work_dir=work_dir,
            zsign_dir=app.config["ZSIGN_DIR"],
        )

        ota_dir = app.config["OTA_DIR"]
        ttl_hours = app.config["OTA_TTL_HOURS"]
        signing.gc_ota(ota_dir, ttl_hours * 3600, app.config["OTA_MAX_ENTRIES"])
        published = signing.publish_ota(ota_dir, out_path, info, _base_url())

        return jsonify(
            {
                "success": True,
                "fileName": signing.safe_signed_name(ipa_file.filename or "app.ipa"),
                "size": published["size"],
                "app": {
                    "title": info.get("signedTitle") or info.get("title") or "App",
                    "bundleId": info.get("signedBundleId") or info.get("bundleId") or "",
                    "version": info.get("signedVersion") or info.get("version") or "",
                    "build": info.get("signedBuild") or info.get("build") or "",
                    "minOs": info.get("minOs") or "",
                },
                "warnings": warnings,
                "installUrl": published["installUrl"],
                "manifestUrl": published["manifestUrl"],
                "ipaUrl": published["ipaUrl"],
                "iconUrl": published["iconUrl"],
                "expiresInHours": ttl_hours,
            }
        )
    except signing.SigningError as exc:
        return _error(str(exc), 400)
    except RequestEntityTooLarge:
        raise
    except Exception:  # noqa: BLE001
        app.logger.exception("Error inesperado en /api/sign")
        return _error("No se pudo firmar la IPA. Intenta de nuevo o revisa el certificado.", 500)
    finally:
        shutil.rmtree(work_dir, ignore_errors=True)
        SIGN_SLOTS.release()


def _send_ota_file(oid: str, filename: str, mimetype: str, download_name: str | None = None, cache: bool = True):
    dest = signing.ota_entry_dir(app.config["OTA_DIR"], oid)
    if not dest:
        abort(404)
    path = os.path.join(dest, filename)
    if not os.path.isfile(path):
        abort(404)
    response = send_file(path, mimetype=mimetype, conditional=True, download_name=download_name)
    if cache:
        response.headers["Cache-Control"] = "public, max-age=86400"
    else:
        response.headers["Cache-Control"] = "no-store"
    return response


@app.route("/ota/<oid>/manifest.plist")
def ota_manifest(oid):
    return _send_ota_file(oid, "manifest.plist", "text/xml", cache=False)


@app.route("/ota/<oid>/app.ipa")
def ota_ipa(oid):
    return _send_ota_file(oid, "app.ipa", "application/octet-stream", download_name="app.ipa")


@app.route("/ota/<oid>/icon.png")
def ota_icon(oid):
    return _send_ota_file(oid, "icon.png", "image/png")


if __name__ == "__main__":
    app.run(
        host=os.environ.get("HOST", "0.0.0.0"),
        port=_env_int("PORT", 8000),
        debug=os.environ.get("FLASK_DEBUG", "").strip() in ("1", "true", "yes"),
    )
