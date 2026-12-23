# NoxSign

> **IPA SIGNER · ON-DEVICE** — firma, instala y gestiona tus IPAs sin salir del iPhone.

![CI](https://github.com/bnxyung2008g/NoxSign/actions/workflows/ci.yml/badge.svg)
![CodeQL](https://github.com/bnxyung2008g/NoxSign/actions/workflows/codeql.yml/badge.svg)
![Python](https://img.shields.io/badge/Python-3.12%20%7C%203.13-3776AB?logo=python&logoColor=white)
![SwiftUI](https://img.shields.io/badge/iOS-SwiftUI-0D96F6?logo=swift&logoColor=white)

NoxSign es un firmador e instalador de IPA para iOS en dos formatos: **app iOS nativa** (estilo GBox/ESign, con firma e instalación en el dispositivo) y **web** (Flask + zsign en servidor). Tema negro infinito con acentos violeta y cian, logo propio y gestión completa de UDIDs.

## App iOS (IPA tipo GBox/ESign)

Proyecto SwiftUI en `ios/` para iOS 16+ que convierte tu iPhone en un firmador e instalador completo:

- **Active Group**: importa `.p12`/`.pfx` + contraseña + `.mobileprovision`; valida el certificado, vencimiento, equipo, App ID y dispositivos. El grupo activo se usa para firmar y puedes cambiar de grupo desde la hoja de firma.
- **Importación cómoda**: selectores para `.p12`/`.pfx` y `.mobileprovision`, apertura desde otras apps ("Abrir con NoxSign") y hoja de importación precargada cuando compartes archivos de certificado.
- **Gestión de UDIDs**:
  - Lista manual de dispositivos (añadir, editar, eliminar, buscar, copiar UDID).
  - **Registro automático del UDID de este iPhone** con el servicio de perfiles de Apple: NoxSign levanta un servidor local, muestra una página en Safari y entrega un perfil temporal `.mobileconfig`; cuando iOS lo instala, el dispositivo reporta su UDID, modelo y versión de iOS a NoxSign. El perfil se puede borrar después en Ajustes.
  - Sincronización de UDIDs desde los perfiles `.mobileprovision` importados y cobertura contra el grupo activo (badges **CUBIERTO**, **FUERA DEL PERFIL** o **SIN GRUPO**; los perfiles Enterprise cubren todos).
  - Exportación de la lista en CSV y sincronización masiva de todos los perfiles.
- **Firma en el dispositivo** con [`Zsign-Package`](https://github.com/khcrysalis/Zsign-Package) (equivalente a zsign para iOS): extrae la IPA, parchea `Info.plist` (bundle ID, nombre, versión, build), inyecta `.dylib` opcional, firma con el grupo activo, verifica `embedded.mobileprovision` + ejecutable firmado y vuelve a empaquetar la IPA.
- **Biblioteca de apps**: importa IPAs desde Archivos, por URL o desde fuentes; guarda metadatos e iconos, muestra importadas y firmadas, y permite compartir/eliminar.
- **Fuentes tipo AltStore**: añade URLs de `source.json`, navega las apps, mira versiones y descarga IPAs directamente.
- **Instalación OTA local**: servidor HTTP embebido (`NWListener`) con `manifest.plist` y Rangos para `/app.ipa`; abre `itms-services://` (el instalador de iOS) directamente sin servidor externo, con página `/install` de respaldo en Safari (y apertura automática si el sistema rechaza el esquema `itms-services`). Opción de usar IP local o `127.0.0.1`.
- **Entitlements personalizados**: editor por grupo (`.plist`) para firmar con permisos extra.
- **Archivos y ajustes**: compartición de archivos activada (`Documents/NoxSign`), limpieza de temporales, registro de UDIDs, enlaces de comunidad y créditos.

> La app se distribuye como **IPA sin firmar** generada por Codemagic. Para instalarla la primera vez, fírmala con tu certificado usando la web de NoxSign, Feather/ESign/AltStore/Sideloadly, o ábrela desde Xcode en macOS (requiere un perfil que incluya el UDID de tu iPhone o sea Enterprise).

### Compilar la app iOS

- En Codemagic: lanza el workflow **`noxsign-ios`** (ver sección Codemagic). Produce `NoxSign-iOS-v<versión>-<commit>-unsigned.ipa` con `.sha256` y manifest.
- En macOS con Xcode 16+ (probado con Xcode 26.6): abre `ios/NoxSign.xcodeproj`, esquema `NoxSign`. Los paquetes SwiftPM (`Zsign-Package`, `ZIPFoundation`) se resuelven solos.

## Web

Firmador e instalador básico de IPA para iOS: importa tu certificado, revisa que el perfil sea compatible, prepara la IPA firmada e instálala por OTA o descárgala.

- Flujo ordenado en 3 pasos: **Certificado → IPA → Instalar**
- Interfaz responsive en español con tema negro/violeta/cian, sin frameworks externos
- Aviso claro si el certificado/perfil está vencido o si el App ID no coincide con el bundle de la IPA
- Enlaces OTA temporales (24 h por defecto) con limpieza automática
- El certificado y la contraseña solo viven en un directorio temporal que se borra al terminar

## Cómo funciona (web)

1. **Importa tu certificado**: sube tu `.p12` / `.pfx`, su contraseña y tu `.mobileprovision`. El servidor extrae la información del certificado y del perfil (equipo, App ID, vencimiento, dispositivos y tipo) sin guardar los archivos.
2. **Prepara la IPA**: sube tu `.ipa`. Se valida el `Info.plist`, se firma con `zsign` y se revisa que el `application-identifier` del perfil coincida con el bundle de la app. Si no coincide, se muestra un aviso (no se cambia el bundle en silencio).
3. **Instala o descarga**: se publica un `manifest.plist` OTA y la IPA firmada. Puedes abrir el enlace de instalación en Safari del iPhone o descargar la IPA.

> En iPhone, la instalación OTA funciona desde **Safari**. El perfil debe incluir el UDID del dispositivo (o ser Enterprise) y no estar vencido.

## Estructura

```
noxsign/
├── app.py                  # Flask: páginas, /api/inspect, /api/sign y rutas OTA
├── signing.py              # Validación de .p12/.mobileprovision, IPA, zsign y OTA
├── gunicorn.conf.py        # Configuración de producción (1 worker, 8 hilos)
├── codemagic.yaml          # CI: web (noxsign-ci) + app iOS (noxsign-ios)
├── Procfile                # Start command para Render/Heroku-like
├── render.yaml             # Blueprint opcional para Render
├── requirements.txt        # Dependencias de ejecución
├── requirements-dev.txt    # Dependencias de pruebas
├── ios/
│   ├── NoxSign.xcodeproj/  # Proyecto Xcode (esquema compartido NoxSign)
│   ├── Config/Info.plist   # Documentos, ATS local, esquema noxsign, audio de fondo y tipos .p12/.pfx/.mobileprovision/.ipa
│   └── NoxSign/
│       ├── NoxSignApp.swift # Entrada, pestañas (Inicio, Apps, Grupos, UDIDs, Ajustes) y overlays
│       ├── Models.swift    # Grupos, apps, opciones de firma, fuentes y dispositivos registrados
│       ├── Theme.swift     # Tema negro infinito con acentos violeta/cian
│       ├── Services/       # Certificados, IPA/ZIP, zsign, fuentes, OTA, Keychain, servidor de captura UDID
│       ├── State/          # AppState (grupos, biblioteca, fuentes, firma, UDIDs) y captura de UDID
│       ├── Views/          # Inicio, Apps, Grupos, UDIDs, Fuentes, Ajustes, hojas
│       └── Assets.xcassets # AppIcon, AccentColor y BrandLogo
├── static/
│   ├── index.html          # UI en español
│   ├── styles.css          # Tema oscuro responsive
│   ├── app.js              # Lógica del flujo (fetch, drop zones, estados)
│   └── favicon.svg         # Marca N de NoxSign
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

### Docker

El repo incluye `Dockerfile` (Python 3.12 slim, usuario sin privilegios y healthcheck):

```bash
docker build -t noxsign .
docker run --rm -p 8000:8000 \
  -e PUBLIC_BASE_URL=https://firma.example.com \
  noxsign
```

Para conservar los enlaces OTA entre reinicios, monta un volumen en `/app/ota_store`.

### Render

El repo incluye `render.yaml` (servicio `noxsign`). Pasos manuales equivalentes:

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

El repo incluye `codemagic.yaml` con dos workflows:

### `noxsign-ci` — NoxSign web (“Compilar y empaquetar”)

1. Crea un virtualenv con el Python de la imagen y instala `requirements-dev.txt`.
2. Compila el bytecode (`compileall`), importa la app y ejecuta los tests con `pytest`.
3. Descarga y verifica el binario `zsign` para macOS arm64.
4. Empaqueta un release `NoxSign-v<versión>-<commit>.zip` con su `.sha256` y manifest.

### `noxsign-ios` — NoxSign iOS (“IPA sin firmar”)

1. Resuelve los paquetes SwiftPM (`Zsign-Package` y `ZIPFoundation`).
2. Compila `ios/NoxSign.xcodeproj`, esquema `NoxSign`, configuración `Release` para `iphoneos` sin firma (`CODE_SIGNING_ALLOWED=NO`).
3. Empaqueta `Payload/NoxSign.app` como `NoxSign-iOS-v<versión>-<commit>-unsigned.ipa` con su `.sha256` y manifest.

Ambos se disparan con `push` y `pull_request` sobre `main` (necesita el webhook de GitLab configurado en Codemagic; también puedes lanzarlo manualmente con **Start new build**).

- Workflows: `noxsign-ci`, `noxsign-ios`
- Máquina: `mac_mini_m2` con Xcode 26.6 (Python 3.12.7 incluido)
- Artefactos web: `dist/*.zip`, `dist/*.sha256`, `dist/*-manifest.txt`, `artifacts/pytest.txt`
- Artefactos iOS: `dist/*.ipa`, `dist/*.sha256`, `dist/*-manifest.txt`, `artifacts/xcodebuild.txt`

Para validar el YAML localmente puedes usar el esquema oficial: <https://codemagic.io/codemagic-schema.json>.

## API

| Método | Ruta | Descripción |
| --- | --- | --- |
| `GET` | `/api/health` | Estado del servicio (`service: "noxsign"`) |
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
- En la app iOS, los UDIDs registrados se guardan solo en el dispositivo; el perfil temporal de registro UDID puede eliminarse en Ajustes de iOS después de usarlo.

## Comunidad

- Telegram: <https://t.me/projectbnxyung7>
- Discord: <https://discord.gg/projectbnxyung7>
- YouTube: <https://www.youtube.com/@bnxyung7>

## Documentación y contribuir

- [Guía de uso](docs/GUIA_USO.md)
- [Arquitectura](docs/ARQUITECTURA.md)
- [Contribuir](CONTRIBUTING.md)
- [Política de seguridad](SECURITY.md)

## Autor

**BNXYUNG7** — <jaykonjustin@gmail.com>

© 2026 BNXYUNG7. Todos los derechos reservados.
