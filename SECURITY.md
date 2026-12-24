# Política de seguridad

## Versiones compatibles

La versión `1.0.x` de NoxSign (web y app iOS) recibe correcciones de seguridad.

## Cómo reportar una vulnerabilidad

Si encuentras una vulnerabilidad, **no abras un issue público**. Repórtala en privado por Discord:

**BNXYUNG7** — <https://discord.gg/projectbnxyung7>

Incluye, si es posible:

- Descripción del problema y su impacto.
- Pasos para reproducirlo o una prueba de concepto mínima.
- Plataforma afectada (web Flask o app iOS) y versión.
- Cualquier sugerencia de mitigación o corrección.

Responderé lo antes posible para confirmar la recepción, pedir aclaraciones si hacen falta y coordinar la corrección y publicación.

## Alcance

NoxSign procesa certificados y perfiles de firma de iOS:

- **Dentro del alcance**: ejecución remota de código, lectura de archivos fuera del directorio temporal, inyección en las páginas HTML, SSRF, path traversal en enlaces OTA, filtración de contraseñas en logs/errores, bypass de los límites de subida o de concurrencia, y problemas de privacidad en la app iOS.
- **Fuera del alcance**: certificados o perfiles aportados por el propio usuario, limitaciones conocidas de iOS/Apple, y ataques que requieran acceso físico al dispositivo desbloqueado.

## Buenas prácticas para usuarios

- No compartas tu `.p12`, su contraseña ni tu `.mobileprovision` con nadie.
- Usa certificados de desarrollador que controles y contenido que tengas permiso para firmar o instalar.
- NoxSign no verifica la autenticidad del certificado contra Apple: solo comprueba que sea legible, que tenga clave privada y que no esté vencido.
- En la web, los archivos del certificado y la contraseña se usan en un directorio temporal y se borran al terminar cada operación.
- En la app iOS, los UDIDs registrados se guardan solo en el dispositivo y el perfil temporal de registro puede eliminarse en Ajustes de iOS.
