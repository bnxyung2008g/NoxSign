# Arquitectura de NoxSign

NoxSign tiene dos productos que comparten el mismo propósito (firmar e instalar IPAs) pero viven en entornos distintos:

- **Web** (`app.py`, `signing.py`, `static/`): Flask + zsign en un servidor Linux/macOS.
- **App iOS** (`ios/NoxSign/`): SwiftUI + Zsign-Package, todo en el dispositivo.

La marca, los colores y los enlaces de comunidad son los mismos en ambos.

## Visión general

```
                    ┌──────────────────────────────┐
                    │        NoxSign Web           │
  Navegador  ──────▶│  Flask (app.py)              │
  (Safari/Chrome)   │   ├─ /api/inspect            │
                    │   ├─ /api/sign               │
                    │   └─ /ota/<oid>/...          │
                    └──────────┬───────────────────┘
                               │
                               ▼
                    ┌──────────────────────────────┐
                    │  signing.py                  │
                    │   ├─ inspección p12/perfil   │
                    │   ├─ lectura Info.plist IPA  │
                    │   ├─ zsign (subprocess)      │
                    │   └─ publicación OTA + GC    │
                    └──────────────────────────────┘
```

```
                    ┌──────────────────────────────┐
                    │      NoxSign iOS (SwiftUI)   │
                    │  NoxSignApp / ContentView    │
                    │   ├─ Inicio                  │
                    │   ├─ Apps                    │
                    │   ├─ Grupos                  │
                    │   ├─ UDIDs                   │
                    │   └─ Ajustes                 │
                    └──────────┬───────────────────┘
                               │
               ┌───────────────┼────────────────┐
               ▼               ▼                ▼
      ┌────────────────┐ ┌─────────────┐ ┌──────────────────┐
      │ AppState       │ │ Servicios   │ │ Servidores HTTP  │
      │ (estado y      │ │ certificado,│ │ locales (NWListener)
      │  persistencia) │ │ firma, ZIP, │ │  ├─ OTA / .ipa   │
      │                │ │ fuentes     │ │  └─ registro UDID│
      └────────────────┘ └─────────────┘ └──────────────────┘
```

## Web (Flask)

### Rutas (`app.py`)

| Ruta | Método | Función |
| --- | --- | --- |
| `/` | GET | Sirve `static/index.html` (flujo en 3 pasos). |
| `/api/health` | GET | Estado del servicio y plataforma de zsign. |
| `/api/inspect` | POST | Valida `.p12`/`.pfx` + `.mobileprovision` sin firmar. |
| `/api/sign` | POST | Firma la IPA con zsign y publica el enlace OTA. |
| `/ota/<oid>/manifest.plist` | GET | Manifest OTA (`no-store`). |
| `/ota/<oid>/app.ipa` | GET | IPA firmada con soporte de `Range`. |
| `/ota/<oid>/icon.png` | GET | Icono extraído de la IPA, si existe. |

### Lógica de firma (`signing.py`)

1. `inspect_credentials()` abre el PKCS#12 con `cryptography`, extrae el certificado y resume el perfil (`parse_profile`).
2. `read_ipa_info()` abre la IPA como ZIP, lee `Payload/*.app/Info.plist` y busca un icono PNG.
3. `compatibility_warnings()` avisa si el App ID del perfil no coincide con el bundle de la IPA o si es comodín.
4. `sign_ipa()` ejecuta `zsign` mediante lista de argumentos (sin shell), con límite de tiempo (`ZSIGN_MAX_SECONDS`) y sin exponer la contraseña en errores (`_sanitize_detail`).
5. `publish_ota()` mueve la IPA firmada a un directorio con identificador aleatorio, escribe `manifest.plist` y devuelve las URLs.
6. `gc_ota()` elimina entradas vencidas (`OTA_TTL_HOURS`) o sobrantes (`OTA_MAX_ENTRIES`).

El servidor no guarda en disco los archivos del certificado: se escriben en un directorio temporal que se borra al finalizar la petición (`api_sign`). Los límites de concurrencia se controlan con semáforos (`SIGN_SLOTS`, `INSPECT_SLOTS`).

### Seguridad web

- Cabeceras en todas las respuestas (`X-Content-Type-Options`, `Referrer-Policy`, `X-Frame-Options`, `Permissions-Policy`) y CSP en el HTML.
- Validación de extensiones, tamaños máximos (`MAX_UPLOAD_MB`, `MAX_CREDENTIAL_BYTES`) y de tokens OTA (`OTA_OID_RE`).
- `ProxyFix` para deducir la URL pública detrás de proxy o con `PUBLIC_BASE_URL`.

## App iOS (SwiftUI)

### Capas

- **Entrada**: `NoxSignApp.swift` crea `AppState` e `InstallManager`, escucha `onOpenURL` para abrir `.ipa`, `.p12`, `.pfx` y `.mobileprovision` desde otras apps y muestra las hojas globales.
- **Estado**: `State/AppState.swift` centraliza grupos, biblioteca de IPAs, fuentes, UDIDs, ajustes y toasts. `State/UDIDCaptureManager.swift` controla el registro de UDID.
- **Servicios**:
  - `CertificateService`: inspección de PKCS#12 y perfiles, incluido `ProvisionedDevices`.
  - `GroupStore`: persistencia de grupos (metadatos, `.p12`, perfil y entitlements).
  - `IPAService` y `SigningService`: parseo/empaquetado ZIP, parcheo de `Info.plist`, extracción de icono, firma con Zsign-Package y verificación de `embedded.mobileprovision` y ejecutable.
  - `SourceService`: repositorios AltStore (`source.json`).
  - `LocalHTTPServer`: servidor local para OTA (`manifest.plist`, `/app.ipa` con rangos, icono y página `/install`).
  - `InstallManager`: prepara la sesión OTA, mantiene la app despierta y abre `itms-services://` o la página `/install` en Safari.
  - `UDIDCaptureServer`: servidor local que entrega un `.mobileconfig` de tipo Profile Service y recibe el UDID.
- **Vistas**: `Inicio`, `Apps`, `Grupos`, `UDIDs` (`DevicesView`, `UDIDCaptureSheet`), `Ajustes`, detalle de app/grupo, hojas de importación y firma.

### Instalación OTA local

```
SignSheet ──▶ SigningService ──▶ IPA firmada en Application Support
                                      │
InstallSheet ◀── InstallManager ◀─────┘
     │                 │
     │                 ├─ LocalHTTPServer (127.0.0.1 o IP local)
     │                 │    ├─ /manifest.plist
     │                 │    ├─ /app.ipa (Range)
     │                 │    ├─ /icon.png
     │                 │    └─ /install (página de respaldo)
     │                 └─ UIApplication.open(itms-services://...)
     ▼
Instalador de iOS (o Safari con la página /install si el esquema falla)
```

### Registro automático de UDID

1. El usuario pulsa «Registrar UDID de este dispositivo» en la pestaña **UDIDs**.
2. `UDIDCaptureManager` inicia `UDIDCaptureServer` en `127.0.0.1` con puerto dinámico y mantiene la app activa (audio silencioso en bucle + tarea de fondo).
3. El servidor sirve una página HTML y `/udid.mobileconfig` con `Content-Type: application/x-apple-aspen-config` y `PayloadType = "Profile Service"`.
4. iOS instala el perfil temporal y hace `POST /udid` con un plist (`UDID`, `PRODUCT`, `VERSION`).
5. `UDIDCaptureServer` valida el UDID, lo envía a `AppState.registerCapturedUDID` y responde una página de confirmación. El UDID queda en `devices.json` y se contrasta con el grupo activo para mostrar cobertura.

### Persistencia y privacidad

- Archivos de la app en `Documents/NoxSign` (IPAs visibles en la app Archivos) y datos internos en Application Support (`devices.json`, grupos, biblioteca).
- Contraseñas de grupos en el Keychain; los UDIDs solo se guardan en el dispositivo.
- El perfil temporal de registro UDID puede eliminarse en Ajustes de iOS.

## Pruebas y CI

- `tests/test_app.py`: inspect, sign, OTA, GC, límites de subida y cabeceras.
- GitHub Actions (`.github/workflows/ci.yml`): `compileall` + `pytest` en Python 3.12 y 3.13.
- Codemagic (`codemagic.yaml`): `noxsign-ci` (web + zsign) y `noxsign-ios` (IPA sin firmar con Xcode 26.6).

## Más documentación

- [README](../README.md)
- [Guía de uso](GUIA_USO.md)
- [Contribuir](../CONTRIBUTING.md)
- [Seguridad](../SECURITY.md)
