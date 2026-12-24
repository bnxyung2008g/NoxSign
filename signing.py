# -*- coding: utf-8 -*-
"""Servicio de firma e instalación de IPA para NoxSign.

La firma se delega al binario `zsign`. El servidor no guarda certificados ni
contraseñas: se usan en un directorio temporal que se borra al terminar.
"""

from __future__ import annotations

import copy
import os
import plistlib
import platform
import re
import secrets
import shutil
import subprocess
import tarfile
import threading
import time
import urllib.parse
import urllib.request
import zipfile
from datetime import datetime, timezone

ZSIGN_VERSION = os.environ.get("ZSIGN_VERSION", "v1.1.3")
ZSIGN_URLS = {
    "linux": f"https://github.com/zhlynn/zsign/releases/download/{ZSIGN_VERSION}/zsign-linux-x86_64.tar.gz",
    "linux_arm": f"https://github.com/zhlynn/zsign/releases/download/{ZSIGN_VERSION}/zsign-linux-aarch64.tar.gz",
    "macos": f"https://github.com/zhlynn/zsign/releases/download/{ZSIGN_VERSION}/zsign-macos-arm64.tar.gz",
}
ZSIGN_MAX_SECONDS = int(os.environ.get("ZSIGN_MAX_SECONDS", "300"))

OTA_OID_RE = re.compile(r"^[A-Za-z0-9_-]{16,64}$")
BUNDLE_ID_RE = re.compile(r"^[A-Za-z0-9._-]{1,155}$")

_zsign_lock = threading.Lock()
_zsign_path: str | None = None


class SigningError(Exception):
    """Error legible para el usuario."""


# --------------------------------------------------------------- utilidades


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _to_utc(value) -> datetime | None:
    if not isinstance(value, datetime):
        return None
    if value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value.astimezone(timezone.utc)


def _iso(value: datetime | None) -> str | None:
    return value.isoformat() if value else None


def parse_profile(data: bytes) -> dict:
    """Extrae el plist XML embebido en un .mobileprovision (contenedor CMS)."""
    start = data.find(b"<?xml")
    end = data.find(b"</plist>")
    if start < 0 or end < 0 or end < start:
        raise SigningError("No se pudo leer el .mobileprovision. ¿Es un perfil válido?")
    try:
        plist = plistlib.loads(data[start : end + 8])
    except Exception as exc:  # noqa: BLE001 - se convierte en error de usuario
        raise SigningError("El .mobileprovision está dañado o no es un plist válido.") from exc
    if not isinstance(plist, dict):
        raise SigningError("El .mobileprovision no tiene el formato esperado.")
    return plist


def _load_p12(data: bytes, password: bytes):
    try:
        from cryptography.hazmat.primitives.serialization import pkcs12
    except ImportError as exc:  # pragma: no cover
        raise SigningError("Falta la dependencia cryptography en el servidor.") from exc
    try:
        key, cert, cas = pkcs12.load_key_and_certificates(data, password)
    except Exception as exc:  # noqa: BLE001
        text = str(exc).lower()
        if any(token in text for token in ("mac", "password", "decrypt", "invalid")):
            raise SigningError("Contraseña incorrecta o archivo .p12 dañado.") from exc
        raise SigningError("No se pudo leer el .p12: archivo inválido o contraseña incorrecta.") from exc
    if cert is None:
        raise SigningError("El .p12 no contiene un certificado de firma.")
    if key is None:
        raise SigningError("El .p12 no contiene la clave privada del certificado.")
    return key, cert, cas


def _name_field(name, field: str) -> str:
    values = []
    for rdn in getattr(name, "rdns", []):
        for attr in rdn:
            if getattr(attr, "oid", None) is not None and attr.oid._name == field:
                values.append(str(attr.value))
    return ", ".join(values)


def _certificate_summary(cert) -> dict:
    now = _now()
    not_before = _to_utc(getattr(cert, "not_valid_before_utc", None) or getattr(cert, "not_valid_before", None))
    not_after = _to_utc(getattr(cert, "not_valid_after_utc", None) or getattr(cert, "not_valid_after", None))
    common = _name_field(cert.subject, "commonName")
    org = _name_field(cert.subject, "organizationName")
    issuer_cn = _name_field(cert.issuer, "commonName")
    issuer_org = _name_field(cert.issuer, "organizationName")
    expired = bool(not_after and now > not_after)
    not_yet_valid = bool(not_before and now < not_before)
    days_left = (not_after - now).days if not_after else None
    return {
        "commonName": common or "Certificado",
        "organization": org,
        "subject": common or _name_field(cert.subject, "commonName") or "Certificado",
        "issuer": ", ".join(part for part in (issuer_org, issuer_cn) if part) or "—",
        "serial": format(cert.serial_number, "x"),
        "notBefore": _iso(not_before),
        "notAfter": _iso(not_after),
        "expired": expired,
        "notYetValid": not_yet_valid,
        "daysLeft": days_left,
        "valid": not expired and not not_yet_valid,
    }


def _profile_summary(plist: dict) -> dict:
    now = _now()
    expiry = _to_utc(plist.get("ExpirationDate"))
    created = _to_utc(plist.get("CreationDate"))
    devices = plist.get("ProvisionedDevices") or []
    if not isinstance(devices, list):
        devices = []
    expiry_expired = bool(expiry and now > expiry)
    days_left = (expiry - now).days if expiry else None
    ent = plist.get("Entitlements") or {}
    if not isinstance(ent, dict):
        ent = {}
    app_id = str(ent.get("application-identifier") or "")
    provisioned_all = bool(plist.get("ProvisionsAllDevices"))
    if provisioned_all:
        kind = "Enterprise"
    elif devices:
        kind = "Ad Hoc / Development"
    else:
        kind = "Development"
    team_ids = plist.get("TeamIdentifier") or []
    if isinstance(team_ids, str):
        team_ids = [team_ids]
    return {
        "name": str(plist.get("Name") or "Perfil"),
        "uuid": str(plist.get("UUID") or ""),
        "appIdName": str(plist.get("AppIDName") or ""),
        "teamName": str(plist.get("TeamName") or ""),
        "teamId": str(team_ids[0] if team_ids else ""),
        "creationDate": _iso(created),
        "expirationDate": _iso(expiry),
        "expired": expiry_expired,
        "daysLeft": days_left,
        "valid": not expiry_expired,
        "provisionsAllDevices": provisioned_all,
        "deviceCount": len(devices),
        "devices": [str(d) for d in devices[:40]],
        "platforms": [str(p) for p in (plist.get("Platform") or [])],
        "kind": kind,
        "applicationIdentifier": app_id,
        "getTaskAllow": bool(ent.get("get-task-allow")),
        "apsEnvironment": ent.get("aps-environment"),
        "betaReportsActive": bool(ent.get("beta-reports-active")),
    }


def inspect_credentials(p12_data: bytes, password: str, profile_data: bytes) -> dict:
    """Analiza .p12 + .mobileprovision y devuelve un informe con avisos/bloqueos."""
    if not p12_data:
        raise SigningError("Falta el archivo .p12 o .pfx.")
    if not profile_data:
        raise SigningError("Falta el archivo .mobileprovision.")

    _, cert, _ = _load_p12(p12_data, password.encode("utf-8"))
    plist = parse_profile(profile_data)
    certificate = _certificate_summary(cert)
    provision = _profile_summary(plist)

    blockers: list[str] = []
    warnings: list[str] = []

    if certificate["expired"]:
        blockers.append("El certificado está vencido. Renueva el certificado antes de firmar.")
    elif certificate["notYetValid"]:
        blockers.append("El certificado aún no es válido (fecha de inicio futura).")

    if provision["expired"]:
        blockers.append("El provisioning profile está vencido. Genera o descarga uno nuevo.")
    if not provision["applicationIdentifier"]:
        warnings.append("El perfil no declara application-identifier; algunos servicios de iOS pueden rechazar la app.")

    app_id = provision["applicationIdentifier"]
    if "*" in app_id:
        warnings.append(
            "Perfil comodín (*): al firmar se fija application-identifier con el bundle elegido "
            "(equipo + bundle) para que iOS y Shortcuts reconozcan la app."
        )

    return {
        "ready": not blockers,
        "blockers": blockers,
        "warnings": warnings,
        "certificate": certificate,
        "provision": provision,
    }


# ------------------------------------------------------------------- IPA


def read_ipa_info(ipa_path: str) -> dict:
    info: dict = {}
    try:
        zf = zipfile.ZipFile(ipa_path)
    except zipfile.BadZipFile as exc:
        raise SigningError("La IPA no es un archivo ZIP/IPA válido.") from exc
    with zf:
        names = zf.namelist()
        info_name = next(
            (n for n in names if re.match(r"^Payload/[^/]+\.app/Info\.plist$", n)),
            None,
        )
        if not info_name:
            raise SigningError("La IPA no contiene Payload/*.app/Info.plist.")
        try:
            plist = plistlib.loads(zf.read(info_name))
        except Exception as exc:  # noqa: BLE001
            raise SigningError("El Info.plist de la IPA está dañado.") from exc
        if not isinstance(plist, dict):
            raise SigningError("El Info.plist de la IPA no tiene el formato esperado.")
        bundle_id = str(plist.get("CFBundleIdentifier") or "").strip()
        if not bundle_id:
            raise SigningError("La IPA no declara CFBundleIdentifier.")
        title = str(plist.get("CFBundleDisplayName") or plist.get("CFBundleName") or "App").strip() or "App"
        info = {
            "title": title[:120],
            "bundleId": bundle_id[:155],
            "version": str(plist.get("CFBundleShortVersionString") or "").strip()[:40],
            "build": str(plist.get("CFBundleVersion") or "").strip()[:40],
            "minOs": str(plist.get("MinimumOSVersion") or "").strip()[:20],
            "icon": None,
        }
        app_dir = info_name.rsplit("/", 1)[0] + "/"
        icons = [
            n for n in names
            if n.startswith(app_dir)
            and n.lower().endswith(".png")
            and "icon" in os.path.basename(n).lower()
            and not os.path.basename(n).startswith("AppIcon")
            and "60x60" not in os.path.basename(n)
        ]
        if not icons:
            icons = [
                n for n in names
                if n.startswith(app_dir)
                and n.lower().endswith(".png")
                and "appicon" in os.path.basename(n).lower()
            ]
        if icons:
            best = max(icons, key=lambda n: zf.getinfo(n).file_size)
            if 0 < zf.getinfo(best).file_size <= 2 * 1024 * 1024:
                try:
                    info["icon"] = zf.read(best)
                except Exception:  # noqa: BLE001
                    info["icon"] = None
    return info


def concretize_entitlements(entitlements: dict, bundle_id: str, team_id: str = "") -> tuple[dict, bool]:
    """Fija los comodines del perfil al bundle real, conservando el resto de claves."""
    result = copy.deepcopy(entitlements)
    changed = False

    def concrete(value: str) -> str | None:
        nonlocal changed
        if "*" not in value:
            return None
        changed = True
        if value == "*":
            return f"{team_id}.{bundle_id}" if team_id else bundle_id
        if value.endswith(".*"):
            return value[:-1] + bundle_id
        index = value.rfind("*")
        return value[:index] + bundle_id + value[index + 1:]

    for key in ("application-identifier", "com.apple.application-identifier"):
        value = result.get(key)
        if isinstance(value, str):
            replaced = concrete(value)
            if replaced is not None:
                result[key] = replaced

    groups = result.get("keychain-access-groups")
    if isinstance(groups, list):
        replaced_groups = []
        for item in groups:
            replaced = concrete(item) if isinstance(item, str) else None
            replaced_groups.append(replaced if replaced is not None else item)
        result["keychain-access-groups"] = replaced_groups
    return result, changed


def ensure_embedded_profile(ipa_path: str, profile_data: bytes) -> bool:
    """Añade embedded.mobileprovision si zsign no lo escribió (perfil comodín)."""
    with zipfile.ZipFile(ipa_path, "r") as zf:
        names = zf.namelist()
        app_dir = next(
            (n.rsplit("/", 1)[0] for n in names if re.match(r"^Payload/[^/]+\.app/Info\.plist$", n)),
            None,
        )
        if not app_dir:
            return False
        target = f"{app_dir}/embedded.mobileprovision"
        if target in names:
            return False
    with zipfile.ZipFile(ipa_path, "a", zipfile.ZIP_DEFLATED) as zf:
        zf.writestr(target, profile_data)
    return True


def compatibility_warnings(ipa_info: dict, provision: dict) -> list[str]:
    warnings: list[str] = []
    app_id = provision.get("applicationIdentifier") or ""
    bundle_id = ipa_info.get("bundleId") or ""
    if app_id and "." in app_id and not app_id.endswith(".*"):
        suffix = app_id.split(".", 1)[1]
        if bundle_id and suffix and suffix != bundle_id:
            warnings.append(
                f"El perfil identifica la app como «{suffix}», pero la IPA tiene bundle «{bundle_id}». "
                "La firma puede instalar, pero iOS/Shortcuts puede rechazarla: usa un perfil cuyo "
                "App ID coincida con el bundle (sin cambiar el bundle de la IPA)."
            )
    return warnings


# ---------------------------------------------------------------- zsign


def _platform_key() -> str | None:
    system = platform.system().lower()
    machine = platform.machine().lower()
    if system == "linux":
        return "linux_arm" if ("aarch64" in machine or "arm64" in machine) else "linux"
    if system == "darwin":
        return "macos"
    return None


def _is_executable(path: str) -> bool:
    return bool(path) and os.path.isfile(path) and os.access(path, os.X_OK)


def ensure_zsign(zsign_dir: str) -> str:
    """Devuelve la ruta a zsign; lo descarga una vez si hace falta."""
    global _zsign_path
    with _zsign_lock:
        override = os.environ.get("ZSIGN_PATH", "").strip()
        if override and _is_executable(override):
            return override
        if _zsign_path and _is_executable(_zsign_path):
            return _zsign_path
        os.makedirs(zsign_dir, exist_ok=True)
        binary = os.path.join(zsign_dir, "zsign")
        if _is_executable(binary):
            _zsign_path = binary
            return binary
        key = _platform_key()
        if key is None:
            raise SigningError(
                "zsign no tiene build automático para este sistema. Define ZSIGN_PATH apuntando al binario."
            )
        url = ZSIGN_URLS[key]
        tgz = os.path.join(zsign_dir, f"zsign-{secrets.token_hex(4)}.tar.gz")
        tmp_binary = os.path.join(zsign_dir, f"zsign-{secrets.token_hex(4)}.tmp")
        try:
            with urllib.request.urlopen(url, timeout=120) as response, open(tgz, "wb") as handle:
                shutil.copyfileobj(response, handle, length=1024 * 1024)
            with tarfile.open(tgz, "r:gz") as tf:
                names = [
                    n for n in tf.getnames()
                    if n.endswith("/zsign") or os.path.basename(n) == "zsign"
                ]
                if not names:
                    raise SigningError("El paquete descargado de zsign no contiene el binario.")
                member = names[0]
                src = tf.extractfile(member)
                if src is None:
                    raise SigningError("No se pudo extraer zsign.")
                with open(tmp_binary, "wb") as out:
                    shutil.copyfileobj(src, out)
            os.chmod(tmp_binary, 0o755)
            os.replace(tmp_binary, binary)
            _zsign_path = binary
            return binary
        except SigningError:
            raise
        except Exception as exc:  # noqa: BLE001
            raise SigningError(f"No se pudo obtener zsign: {exc}") from exc
        finally:
            for path in (tgz, tmp_binary):
                try:
                    if os.path.isfile(path):
                        os.remove(path)
                except OSError:
                    pass


def run_zsign(args: list[str], zsign_dir: str, timeout: int | None = None):
    exe = ensure_zsign(zsign_dir)
    try:
        proc = subprocess.run(
            [exe] + args,
            capture_output=True,
            timeout=timeout or ZSIGN_MAX_SECONDS,
        )
    except subprocess.TimeoutExpired as exc:
        raise SigningError("zsign tardó demasiado y se canceló la firma.") from exc
    out = (proc.stdout or b"").decode("utf-8", "replace")
    err = (proc.stderr or b"").decode("utf-8", "replace")
    return proc.returncode, out, err


def _sanitize_detail(detail: str, password: str) -> str:
    text = detail.strip()[-800:]
    if password:
        text = text.replace(password, "***")
    return text or "zsign no devolvió detalle."


def sign_ipa(
    ipa_path: str,
    p12_path: str,
    profile_path: str,
    password: str,
    options: dict | None,
    work_dir: str,
    zsign_dir: str,
) -> tuple[str, dict, list[str]]:
    """Firma la IPA y devuelve (ruta_salida, info_app, avisos)."""
    ipa_info = read_ipa_info(ipa_path)
    with open(p12_path, "rb") as handle:
        p12_data = handle.read()
    with open(profile_path, "rb") as handle:
        profile_data = handle.read()
    inspection = inspect_credentials(p12_data, password, profile_data)
    if not inspection["ready"]:
        raise SigningError(" ".join(inspection["blockers"]))

    clean: dict[str, str] = {}
    options = options or {}
    bundle_id = str(options.get("bundleId") or "").strip()
    if bundle_id:
        if not BUNDLE_ID_RE.match(bundle_id):
            raise SigningError("El Bundle ID avanzado no es válido.")
        clean["bundleId"] = bundle_id
    for key, limit in (("bundleName", 80), ("bundleVersion", 40), ("minVersion", 20)):
        value = str(options.get(key) or "").strip()
        if value:
            if len(value) > limit or any(ord(ch) < 32 for ch in value):
                raise SigningError(f"El campo {key} no es válido.")
            clean[key] = value

    effective_bundle = clean.get("bundleId") or ipa_info.get("bundleId") or ""
    concrete_app_id: str | None = None
    ent_path = ""
    if effective_bundle:
        profile_plist = parse_profile(profile_data)
        raw_ent = profile_plist.get("Entitlements") or {}
        if isinstance(raw_ent, dict):
            concrete_ent, changed = concretize_entitlements(
                raw_ent, effective_bundle, str(inspection["provision"].get("teamId") or "")
            )
            if changed:
                ent_path = os.path.join(work_dir, "entitlements.plist")
                with open(ent_path, "wb") as handle:
                    handle.write(plistlib.dumps(concrete_ent, fmt=plistlib.FMT_XML))
                concrete_app_id = str(concrete_ent.get("application-identifier") or "")

    out_path = os.path.join(work_dir, "signed.ipa")
    args = ["-k", p12_path]
    if password:
        args += ["-p", password]
    args += ["-m", profile_path, "-o", out_path]
    if ent_path:
        args += ["-e", ent_path]
    if clean.get("bundleId"):
        args += ["-b", clean["bundleId"]]
    if clean.get("bundleName"):
        args += ["-n", clean["bundleName"]]
    if clean.get("bundleVersion"):
        args += ["-r", clean["bundleVersion"]]
    if clean.get("minVersion"):
        args += ["-M", clean["minVersion"]]
    args += ["-z", "9", ipa_path]

    code, out, err = run_zsign(args, zsign_dir)
    if code != 0 or not os.path.isfile(out_path) or os.path.getsize(out_path) == 0:
        detail = _sanitize_detail(err or out or "zsign falló", password)
        raise SigningError(f"Fallo al firmar: {detail}")

    ensure_embedded_profile(out_path, profile_data)
    signed_info = read_ipa_info(out_path)
    effective_bundle = clean.get("bundleId") or signed_info.get("bundleId") or ipa_info.get("bundleId") or ""
    ipa_info["signedTitle"] = signed_info.get("title") if not clean.get("bundleName") else clean["bundleName"]
    ipa_info["signedTitle"] = ipa_info["signedTitle"] or ipa_info.get("title") or "App"
    ipa_info["signedBundleId"] = effective_bundle
    ipa_info["signedVersion"] = signed_info.get("version") if not clean.get("bundleVersion") else clean["bundleVersion"]
    ipa_info["signedVersion"] = ipa_info["signedVersion"] or ipa_info.get("version") or ""
    ipa_info["signedBuild"] = signed_info.get("build") or ipa_info.get("build") or ""
    if not ipa_info.get("icon") and signed_info.get("icon"):
        ipa_info["icon"] = signed_info["icon"]

    warnings = list(inspection.get("warnings") or [])
    if concrete_app_id:
        warnings.append(
            f"Perfil comodín: la firma fijó application-identifier en «{concrete_app_id}» para que coincida con el bundle."
        )
    warnings += compatibility_warnings({"bundleId": effective_bundle}, inspection["provision"])
    return out_path, ipa_info, warnings


# ------------------------------------------------------------------- OTA


def safe_signed_name(original_name: str) -> str:
    base = os.path.basename(original_name or "").strip()
    base = re.sub(r"\.ipa$", "", base, flags=re.I)
    base = re.sub(r"[()\[\]{}]+", " ", base)
    base = re.sub(r"[^A-Za-z0-9._ -]+", "_", base)
    base = re.sub(r"\s+", " ", base).strip(" ._-")[:80]
    if not base:
        base = "NoxSign"
    return f"{base}-signed.ipa"


def gc_ota(ota_dir: str, ttl_seconds: int, max_entries: int) -> None:
    try:
        os.makedirs(ota_dir, exist_ok=True)
        infos = []
        for name in os.listdir(ota_dir):
            path = os.path.join(ota_dir, name)
            if not os.path.isdir(path):
                continue
            try:
                infos.append((os.path.getmtime(path), name))
            except OSError:
                continue
        infos.sort()
        cutoff = time.time() - ttl_seconds
        keep = []
        for mtime, name in infos:
            if mtime < cutoff:
                shutil.rmtree(os.path.join(ota_dir, name), ignore_errors=True)
            else:
                keep.append(name)
        overflow = len(keep) - max_entries
        for name in keep[: max(0, overflow)]:
            shutil.rmtree(os.path.join(ota_dir, name), ignore_errors=True)
    except OSError:
        pass


def ota_entry_dir(ota_dir: str, oid: str) -> str | None:
    if not OTA_OID_RE.match(oid or ""):
        return None
    dest = os.path.join(ota_dir, oid)
    return dest if os.path.isdir(dest) else None


def publish_ota(ota_dir: str, ipa_path: str, app_info: dict, base_url: str) -> dict:
    oid = secrets.token_urlsafe(18)
    dest = os.path.join(ota_dir, oid)
    os.makedirs(dest, exist_ok=True)
    final_ipa = os.path.join(dest, "app.ipa")

    icon = app_info.get("icon")
    if isinstance(icon, (bytes, bytearray)) and 0 < len(icon) <= 2 * 1024 * 1024:
        with open(os.path.join(dest, "icon.png"), "wb") as handle:
            handle.write(icon)

    shutil.move(ipa_path, final_ipa)

    base = base_url.rstrip("/")
    ipa_url = f"{base}/ota/{oid}/app.ipa"
    assets = [{"kind": "software-package", "url": ipa_url}]
    icon_url = None
    if os.path.isfile(os.path.join(dest, "icon.png")):
        icon_url = f"{base}/ota/{oid}/icon.png"
        assets.append({"kind": "display-image", "url": icon_url, "needs-shine": False})
        assets.append({"kind": "full-size-image", "url": icon_url})

    manifest = {
        "items": [
            {
                "assets": assets,
                "metadata": {
                    "bundle-identifier": app_info.get("signedBundleId") or app_info.get("bundleId") or "",
                    "bundle-version": app_info.get("signedBuild") or app_info.get("build") or app_info.get("version") or "",
                    "title": app_info.get("signedTitle") or app_info.get("title") or "App",
                    "kind": "software",
                },
            }
        ]
    }
    manifest_path = os.path.join(dest, "manifest.plist")
    with open(manifest_path, "wb") as handle:
        plistlib.dump(manifest, handle, fmt=plistlib.FMT_XML)

    manifest_url = f"{base}/ota/{oid}/manifest.plist"
    install_url = (
        "itms-services://?action=download-manifest&url="
        + urllib.parse.quote(manifest_url, safe="")
    )
    return {
        "oid": oid,
        "installUrl": install_url,
        "manifestUrl": manifest_url,
        "ipaUrl": ipa_url,
        "iconUrl": icon_url,
        "size": os.path.getsize(final_ipa),
    }
