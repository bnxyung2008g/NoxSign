# Firma X

Firmador e instalador básico de IPA para iOS: importa tu certificado, revisa que el perfil sea compatible, prepara la IPA firmada e instálala por OTA o descárgala.

- Flujo ordenado en 3 pasos: **Certificado → IPA → Instalar**
- Interfaz responsive en español, sin frameworks externos
- Aviso claro si el certificado/perfil está vencido o si el App ID no coincide con el bundle de la IPA
- Enlaces OTA temporales (24 h por defecto) con limpieza automática
- El certificado y la contraseña solo viven en un directorio temporal que se borra al terminar

## Cómo funciona

1. **Importa tu certificado**: sube tu `.p12` / `.pfx`, su contraseña y tu `.mobileprovision`. El servidor extrae la información del certificado y del perfil (equipo, App ID, vencimiento, dispositivos y tipo) sin guardar los archivos.
2. **Prepara la IPA**: sube tu `.ipa`. Se valida el `Info.plist`, se firma con `zsign` y se revisa que el `application-identifier` del perfil coincida con el bundle de la app. Si no coincide, se muestra un aviso (no se cambia el bundle en silencio).
3. **Instala o descarga**: se publica un `manifest.plist` OTA y la IPA firmada. Puedes abrir el enlace de instalación en Safari del iPhone o descargar la IPA.

> En iPhone, la instalación OTA funciona desde **Safari**. El perfil debe incluir el UDID del dispositivo (o ser Enterprise) y no estar vencido.

## Estructura

```
firma-x/
├── app.py                  # Flask: páginas, /api/inspect, /api/sign y rutas OTA
├── signing.py              # Validación de .p12/.mobileprovision, IPA, zsign y OTA
├── gunicorn.conf.py        # Configuración de producción (1 worker, 8 hilos)
├── codemagic.yaml          # CI: compilar, tests, verificar zsign y empaquetar
├── Procfile                # Start command para Render/Heroku-like
├── render.yaml             # Blueprint opcional para Render
├── requirements.txt        # Dependencias de ejecución
├── requirements-dev.txt    # Dependencias de pruebas
├── static/
│   ├── index.html          # UI en español
│   ├── styles.css          # Diseño oscuro responsive
│   ├── app.js              # Lógica del flujo (fetch, drop zones, estados)
│   └── favicon.svg
└── tests/test_app.py       # Pruebas de inspect, sign, OTA, GC y límites
```

## Ejecutar localmente

Requisitos: Python 3.10+ (probado con 3.13).

```bash
py -3 -m venv .venv
# Windows: .venv\Scripts\activate
# Linux/macOS: source .venv/bin/activate
pip install -r requirements-dev.txt
py -3 app.py
```

Abre `http://127.0.0.1:8000`.

Pruebas:

```bash
py -3 -m pytest -q
```

## Producción

La firma usa el binario [`zsign`](https://github.com/zhlynn/zsign). En Linux/macOS el servidor lo descarga automáticamente una vez en `ZSIGN_DIR`; también puedes aportar tu propio binario con `ZSIGN_PATH`.

- El servidor debe correr en **Linux o macOS** para la descarga automática de `zsign` (en Windows define `ZSIGN_PATH`).
- Mantén **1 worker / 1 instancia** si usas disco local para los enlaces OTA, o comparte `OTA_DIR` entre instancias. Los límites de concurrencia (`SIGN_SLOTS`, `INSPECT_SLOTS`) son por proceso.
- Configura `PUBLIC_BASE_URL` con la URL pública (sin `/` final) si estás detrás de proxy; si se omite, se deduce de la petición con `ProxyFix`.

### Render

El repo incluye `render.yaml`. Pasos manuales equivalentes:

- **Build command:** `pip install -r requirements.txt`
- **Start command:** `gunicorn --config gunicorn.conf.py app:app`
- **Health check:** `/api/health`

Variables útiles (ver `.env.example`):

| Variable | Default | Uso |
| --- | --- | --- |
| `PUBLIC_BASE_URL` | vacío | URL pública para `manifest.plist` / enlaces OTA |
| `MAX_UPLOAD_MB` | `420` | Tamaño máximo de subida (IPA incluida) |
| `SIGN_SLOTS` | `2` | Firmas simultáneas |
| `INSPECT_SLOTS` | `4` | Análisis simultáneos |
| `OTA_TTL_HOURS` | `24` | Vigencia de enlaces OTA |
| `OTA_MAX_ENTRIES` | `120` | Máximo de enlaces retenidos |
| `OTA_DIR` | `./ota_store` | Carpeta de IPAs firmadas |
| `ZSIGN_DIR` | `./zsign-bin` | Carpeta del binario zsign |
| `ZSIGN_PATH` | vacío | Ruta a un binario zsign propio |

## Codemagic

El repo incluye `codemagic.yaml` con el workflow **`firma-x-ci`** (“Firma X — Compilar y empaquetar”):

1. Crea un virtualenv con el Python de la imagen y instala `requirements-dev.txt`.
2. Compila el bytecode (`compileall`), importa la app y ejecuta los tests con `pytest`.
3. Descarga y verifica el binario `zsign` para macOS arm64.
4. Empaqueta un release `FirmaX-v<versión>-<commit>.zip` con su `.sha256` y manifest.

Se dispara con `push` y `pull_request` sobre `main` (necesita el webhook de GitLab configurado en Codemagic; también puedes lanzarlo manualmente con **Start new build**).

- Workflow: `firma-x-ci`
- Máquina: `mac_mini_m2` con Xcode 26.6 (Python 3.12.7 incluido)
- Artefactos: `dist/*.zip`, `dist/*.sha256`, `dist/*-manifest.txt`, `artifacts/pytest.txt`

Para validar el YAML localmente puedes usar el esquema oficial: <https://codemagic.io/codemagic-schema.json>.

## API

| Método | Ruta | Descripción |
| --- | --- | --- |
| `GET` | `/api/health` | Estado del servicio |
| `POST` | `/api/inspect` | `multipart/form-data`: `p12`, `provision`, `password` |
| `POST` | `/api/sign` | `multipart/form-data`: `p12`, `provision`, `ipa`, `password` + opcionales `bundleId`, `bundleName`, `bundleVersion`, `minVersion` |
| `GET` | `/ota/<oid>/manifest.plist` | Manifest OTA |
| `GET` | `/ota/<oid>/app.ipa` | IPA firmada (soporta `Range`) |
| `GET` | `/ota/<oid>/icon.png` | Icono de la app (si existe) |

Ejemplo de respuesta de `/api/sign`:

```json
{
  "success": true,
  "fileName": "Demo-signed.ipa",
  "size": 1234567,
  "app": {
    "title": "Demo App",
    "bundleId": "com.example.app",
    "version": "1.2.3",
    "build": "45",
    "minOs": "15.0"
  },
  "warnings": [],
  "installUrl": "itms-services://?action=download-manifest&url=https%3A%2F%2F...",
  "manifestUrl": "https://.../ota/<oid>/manifest.plist",
  "ipaUrl": "https://.../ota/<oid>/app.ipa",
  "iconUrl": "https://.../ota/<oid>/icon.png",
  "expiresInHours": 24
}
```

## Privacidad y seguridad

- El `.p12`, su contraseña y el `.mobileprovision` se usan en un directorio temporal y se eliminan al terminar cada solicitud; no se escriben en base de datos ni logs.
- Las IPAs firmadas se sirven con un identificador aleatorio y se borran al superar `OTA_TTL_HOURS` o `OTA_MAX_ENTRIES`.
- Las llamadas a `zsign` usan lista de argumentos (sin shell) y tiempo máximo configurable (`ZSIGN_MAX_SECONDS`).
- Se validan extensiones, tamaño de subida y nombres de archivo; los enlaces OTA aceptan solo tokens con formato seguro.
- El servidor no verifica la autenticidad del certificado contra Apple: solo revisa que sea legible, que tenga clave privada y que no esté vencido.

## Comunidad

- Telegram: <https://t.me/projectbnxyung7>
- Discord: <https://discord.gg/projectbnxyung7>
- YouTube: <https://www.youtube.com/@bnxyung7>

## Autor

**BNXYUNG7** — <jaykonjustin@gmail.com>

© 2026 BNXYUNG7. Todos los derechos reservados.
