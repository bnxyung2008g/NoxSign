# Guía de uso de NoxSign

Esta guía explica cómo firmar e instalar una IPA con NoxSign, tanto desde la web como desde la app iOS, y cómo gestionar los UDIDs de tus dispositivos.

> Usa únicamente certificados de desarrollador que controles y contenido que tengas permiso para firmar o instalar. NoxSign no incluye certificados, perfiles ni apps.

## 1. Qué necesitas

- Una IPA sin firmar o firmada con otro certificado.
- Tu certificado de firma `.p12` o `.pfx` y su contraseña.
- Tu perfil de aprovisionamiento `.mobileprovision` que incluya el UDID de tu iPhone/iPad o sea Enterprise.
- Opcional: el UDID de tu dispositivo si vas a registrar dispositivos.

## 2. Firmar desde la web

1. **Importa tu certificado**: entra en la web, sube tu `.p12`/`.pfx`, escribe su contraseña y sube el `.mobileprovision`. Pulsa **Analizar certificado**.
2. Revisa el informe: titular del certificado, vencimiento, equipo, App ID, número de dispositivos y avisos. Si el perfil está vencido o el certificado no se puede abrir, se bloquea la firma.
3. **Sube tu IPA** y pulsa **Preparar y firmar IPA**. Opcionalmente puedes cambiar bundle ID, nombre visible, versión o iOS mínimo.
4. **Instala o descarga**: abre el enlace de instalación en **Safari del iPhone** y confirma «Instalar», o descarga la IPA firmada.

El enlace OTA vence a las 24 horas por defecto (configurable con `OTA_TTL_HOURS`) y la IPA firmada se elimina del servidor al superar el límite de retención (`OTA_MAX_ENTRIES`).

### Si la IPA y el perfil no coinciden

Si el App ID del perfil no coincide con el bundle de la IPA, NoxSign muestra un aviso y **no cambia el bundle en silencio**. Lo recomendable es usar un perfil cuyo App ID coincida con el bundle de la IPA. Cambiar el bundle desde las opciones avanzadas puede romper la instalación o los servicios de la app.

## 3. Firmar e instalar desde la app iOS

### Importar un grupo (certificado + perfil)

1. Abre la pestaña **Grupos** y pulsa añadir.
2. Selecciona el `.p12`/`.pfx`, el `.mobileprovision` y escribe la contraseña.
3. Pulsa **Importar grupo**. NoxSign valida el certificado y el perfil, guarda la contraseña en el Keychain y sincroniza los UDIDs del perfil en tu registro de dispositivos.
4. El grupo queda como **Active Group** y se usa para firmar.

También puedes abrir un `.p12`, `.pfx` o `.mobileprovision` desde la app Archivos o desde otra app con «Abrir con NoxSign»: se abrirá la hoja de importación con el archivo ya cargado.

### Firmar una IPA

1. En **Apps**, importa una IPA desde Archivos o por URL, o descárgala desde **Fuentes** (repos tipo AltStore).
2. Entra en la app y pulsa **Firmar**. Elige el grupo activo o cámbialo, ajusta nombre/bundle/versión si hace falta y pulsa firmar.
3. NoxSign extrae la IPA, parchea `Info.plist`, firma con Zsign-Package y comprueba que la IPA firmada tenga `embedded.mobileprovision` y ejecutable.
4. La IPA firmada queda en la biblioteca con el badge **Firmada**.

### Instalar por OTA local

1. En la IPA firmada pulsa **Instalar**. NoxSign levanta un servidor local con `manifest.plist` y la IPA.
2. Pulsa **Abrir instalador de iOS** y confirma «Instalar» en el aviso del sistema.
3. Si iOS no abre el instalador, pulsa **Abrir página de instalación en Safari**: se abrirá `/install`, una página de respaldo con el botón **Instalar ahora**.
4. Si el instalador no conecta, activa **Usar IP local para instalar** en Ajustes y vuelve a abrir la página. Mantén NoxSign abierta hasta que termine la instalación.

## 4. Gestionar UDIDs

La pestaña **UDIDs** reúne todos los dispositivos que pueden instalar tus apps:

- **Registrar el UDID de este dispositivo (automático)**:
  1. Pulsa **Registrar UDID de este dispositivo**.
  2. Pulsa **Abrir en Safari**; se abre la página local de NoxSign.
  3. Pulsa **Descargar perfil de registro** y luego **Permitir**.
  4. iOS abrirá Ajustes › Perfil descargado: pulsa **Instalar** y escribe tu código si lo pide.
  5. Vuelve a NoxSign: el UDID aparece en la hoja y se guarda automáticamente en tu lista. Si quieres, elimina el perfil temporal en Ajustes de iOS › General › VPN y gestión de dispositivos.
- **Sincronizar perfiles**: **Sincronizar UDIDs de mis perfiles** añade los UDIDs incluidos en todos tus `.mobileprovision` importados. En el detalle de un grupo también puedes sincronizar o copiar sus UDIDs.
- **Añadir manualmente**: botón **Añadir**. Se aceptan UDIDs de 40 caracteres hexadecimales o el formato moderno `00008150-XXXXXXXXXXXXXXXX`. Se guardan en mayúsculas y sin espacios.
- **Cobertura**: cada dispositivo muestra **CUBIERTO**, **FUERA DEL PERFIL** o **SIN GRUPO** según el grupo activo. Un perfil Enterprise cubre todos los dispositivos.
- **Buscar, copiar y editar**: usa el buscador o el menú de cada dispositivo.
- **Exportar**: **Exportar lista (CSV)** comparte o guarda tu lista con UDID, nombre, modelo, versión de iOS, nota, fuente y fecha.

Los UDIDs se guardan solo en tu dispositivo (`devices.json` en Application Support).

## 5. Solución de problemas

| Problema | Qué revisar |
| --- | --- |
| «El perfil está vencido» | Regenera el `.mobileprovision` en el portal de Apple e impórtalo de nuevo. |
| La instalación falla tras abrir Safari | Confirma que el UDID del iPhone está incluido en el perfil (o que es Enterprise), que el App ID coincide con el bundle y que el perfil no está vencido. |
| El enlace `itms-services://` no abre nada | Usa la página `/install` en Safari, activa «Usar IP local para instalar» y mantén NoxSign abierta. |
| El perfil de registro de UDID no descarga | Vuelve a NoxSign, pulsa **Abrir en Safari** de nuevo y no cierres la app durante el proceso. |
| La app firmada no aparece en el iPhone | Revisa que la firma terminó sin errores, que el grupo activo no esté vencido y que la IPA firmada tenga `embedded.mobileprovision`. |
| La web responde «El archivo supera el límite» | Ajusta `MAX_UPLOAD_MB` o usa una IPA más pequeña. |

## 6. Privacidad

- **Web**: el `.p12`, su contraseña y el `.mobileprovision` solo viven en un directorio temporal que se borra al terminar cada operación; no se guardan en base de datos ni logs.
- **App iOS**: las contraseñas de los grupos se guardan en el Keychain; las IPAs y los UDIDs se guardan en el dispositivo.
- **Código abierto**: puedes revisar el código y reportar problemas en el repositorio o en la comunidad.

## Comunidad

- Telegram: <https://t.me/projectbnxyung7>
- Discord: <https://discord.gg/projectbnxyung7>
- YouTube: <https://www.youtube.com/@bnxyung7>
