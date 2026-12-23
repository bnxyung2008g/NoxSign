# Contribuir a NoxSign

Gracias por querer mejorar NoxSign. Las contribuciones son bienvenidas siempre que sean cambios reales, útiles y respetuosos con la privacidad.

## Antes de empezar

- Revisa los issues abiertos y las discusiones para evitar trabajo duplicado.
- Para cambios grandes (nuevos módulos, cambios de arquitectura o de interfaz), abre primero un issue o una discusión y acordamos el enfoque.
- No incluyas certificados `.p12`/`.pfx`, contraseñas, perfiles `.mobileprovision` privados, UDIDs reales ni datos personales en issues, discusiones, commits o pull requests.

## Entorno de desarrollo

Requisitos: Python 3.10+ (probado con 3.12 y 3.13).

```bash
python -m venv .venv
# Windows: .venv\Scripts\activate
# Linux/macOS: source .venv/bin/activate
pip install -r requirements-dev.txt
python app.py
```

La app iOS se compila en macOS con Xcode 16+ (o en Codemagic con el workflow `noxsign-ios`). El proyecto está en `ios/NoxSign.xcodeproj`.

## Estilo y convenciones

- **Python**: sigue el estilo del código existente (PEP 8, funciones pequeñas, nombres descriptivos). No uses dependencias nuevas sin justificarlo en el PR.
- **Web**: HTML/CSS/JS sin frameworks externos; mantén la interfaz en español y el tema negro con acentos violeta/cian.
- **Swift**: SwiftUI compatible con iOS 16+, `@MainActor` para el estado, sin APIs exclusivas de macOS.
- **Idioma**: los textos visibles para el usuario, la documentación y los mensajes de commit van en español.

## Pruebas

Antes de abrir un pull request:

```bash
python -m compileall -q app.py signing.py gunicorn.conf.py tests
python -m pytest -q
```

Si el cambio toca la web o el backend, añade o actualiza pruebas en `tests/test_app.py`. Los cambios solo de documentación no necesitan pruebas nuevas.

## Flujo de pull requests

1. Crea una rama desde `main` con un nombre descriptivo (`feat/...`, `fix/...`, `docs/...`, `ci/...`).
2. Haz commits pequeños y claros. Explica el **por qué** del cambio en el mensaje.
3. Completa la plantilla del pull request: resumen, tipo de cambio y cómo se probó.
4. Verifica que la CI de GitHub Actions pase (compilación y `pytest`).
5. Si el PR corrige un issue, enlázalo con `Closes #numero`.

## Seguridad

No publiques vulnerabilidades en issues públicos. Sigue las instrucciones de [SECURITY.md](SECURITY.md).

## Comunidad

- Telegram: <https://t.me/projectbnxyung7>
- Discord: <https://discord.gg/projectbnxyung7>
- YouTube: <https://www.youtube.com/@bnxyung7>

Al contribuir aceptas que tu aporte se publique bajo la licencia y condiciones del proyecto, y que se te acredite como autor del mismo.
