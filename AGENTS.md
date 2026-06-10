# AGENTS.md — Guía para agentes de IA

App macOS (AppKit + Swift puro, sin Xcode project, sin dependencias externas)
que hace borrado seguro de archivos por sobrescritura. Se compila con `swiftc`
directo vía `build.sh`. Solo Apple Silicon (arm64), target mínimo macOS 13.

## Comandos

```bash
# Compilar y empaquetar la app (deja build/Permanent Eraser.app firmada ad-hoc)
./build.sh

# Chequeo rápido de compilación sin empaquetar
swiftc -O -wmo -swift-version 5 -target arm64-apple-macos13.0 \
  -framework AppKit -framework Foundation Sources/*.swift -o /tmp/pe_check

# Test del motor de borrado (crea archivos temporales, los tritura y verifica)
swiftc -O -swift-version 5 -target arm64-apple-macos13.0 \
  Sources/SecureEraser.swift Sources/EraseMethod.swift tests/main.swift -o build/erasetest
./build/erasetest
```

El test debe terminar con `RESULTADO: success` y todas las verificaciones en
`true`, incluida **"DESTINO del symlink intacto: true"** (si eso da `false`,
rompiste la protección de symlinks: bug crítico, no mergear).

## Prueba end-to-end (simula el drag al Dock)

`open -a <app> <archivos>` dispara el mismo evento `application(_:open:)` que
soltar archivos en el icono del Dock. Para correrla sin interacción:

```bash
BID=com.edenwaith.permanenteraser.swift
defaults write $BID WarnBeforeErasing -bool NO
defaults write $BID PlaySoundOnFinish -bool NO
open -a "build/Permanent Eraser.app" /tmp/archivo_descartable
# ... verificar que el archivo desapareció ...
defaults delete $BID   # SIEMPRE restaurar al terminar
```

## Arquitectura (lo no obvio)

- **`SecureEraser.swift`** es el corazón: recorre el árbol (archivos → symlinks
  → carpetas de profunda a superficial), sobrescribe con buffers de 4 MiB y
  borra. Todo corre en una `DispatchQueue` serial propia; a `main` solo van
  snapshots de progreso. La cancelación es un flag con `NSLock`.
- **`AppDelegate.swift`** implementa la política "lanzador" del PE clásico: si
  la app se abrió PARA atender un trabajo (drop al Dock con la app cerrada, o
  menú contextual en frío), al vaciar la cola **suena y se cierra sola**; si ya
  estaba abierta, queda abierta. La decisión se toma una sola vez con el primer
  trabajo (`decideQuitPolicy`). El cierre espera al delegate de `NSSound`
  (`sound(_:didFinishPlaying:)`) con timer de respaldo.
- **Drop al Dock** = `CFBundleDocumentTypes` con `public.item`/`public.folder`
  en `Info.plist` + `application(_:open:)`. No usar los deprecados
  `application:openFiles:`.
- **Menú contextual del Finder** = `NSServices` en `Info.plist` + objeto
  `ServiceProvider` registrado con `NSRegisterServicesProvider(provider,
  "Permanent Eraser")`. El nombre del puerto debe coincidir EXACTO con el
  `NSPortName` del plist: el registro automático (`NSApp.servicesProvider`)
  usaría el nombre del proceso (`PermanentEraser`, sin espacio) y los clics del
  menú nunca llegarían. El selector Swift `eraseFiles(_:userData:error:)`
  corresponde al `NSMessage` `eraseFiles`. Los servicios de terceros pueden
  arrancar deshabilitados: se activan vía `defaults write pbs NSServicesStatus`
  (ver README) y se prueban end-to-end con `NSPerformService("Borrar de forma
  segura", pasteboard)`, que recorre el mismo camino que el clic real.

## Invariantes que NO se pueden romper

1. **Symlinks jamás se siguen.** El escaneo los separa antes de tocar nada y la
   sobrescritura abre con `O_NOFOLLOW` (defensa TOCTOU). El `unlink` borra el
   enlace, nunca el destino.
2. **`F_FULLFSYNC` al final de cada pasada** — sin esto el SO puede fusionar
   pasadas y el multi-pass se vuelve mentira.
3. **En SSD interno default a 1 pasada** (con `optimizeForSSD: true`). Es una
   decisión deliberada alineada con NIST SP 800-88 (en flash la sobrescritura
   múltiple no aporta). El usuario puede forzar todas las pasadas desde
   Preferencias.
4. **Nada de procesos externos ni privilegios elevados.** El original usaba
   `srm` + `AuthorizationExecuteWithPrivileges` y eso es exactamente lo que se
   eliminó. Si un archivo no se puede borrar por permisos, se reporta, no se
   escala.

## Convenciones

- **i18n**: las cadenas visibles van SIEMPRE con `NSLocalizedString` usando el
  texto en inglés como clave (idioma de desarrollo). La traducción al español
  (rioplatense: "arrastrá", "elegí") vive en `Resources/es.lproj/Localizable.strings`
  — toda cadena nueva se agrega ahí. El título del servicio del Finder se
  localiza en `es.lproj/ServicesMenu.strings` (la clave es el `default` del
  `NSMenuItem` en Info.plist).
- `EraseMethod.rawValue` son IDs estables (`fast`/`dod3`/`dod7`/`gutmann`)
  porque se persisten en UserDefaults; el texto visible sale de `displayName`.
  NUNCA localizar un rawValue persistido.
- Swift en modo `-swift-version 5` (el runtime es race-free; si migrás a Swift 6
  estricto, `SecureEraser` debería volverse `actor`).
- Sin SwiftUI, sin storyboards/xib: toda la UI es programática con frames fijos.
- Comentarios en español, estilo del archivo existente.

## Trampas conocidas

- Un archivo con código top-level solo compila si se llama **`main.swift`**.
- `AVAudioFile` (en `Tools/ProcessSound.swift`) finaliza el header **en su
  `deinit`**: si lo creás como variable top-level de un script, el archivo
  queda con 0 frames. Envolvé la escritura en una función.
- Para zipear la `.app` usá **`ditto -c -k --keepParent`**, nunca `zip -r`
  (rompe la firma y los metadatos del bundle).
- La clave de habilitación en `pbs NSServicesStatus` incluye el nombre
  `default` del servicio: si ese nombre cambia, hay que reescribir la entrada
  (`<bundle-id> - <nombre default> - eraseFiles`).
- Tras reinstalar en `/Applications`, borrá `build/Permanent Eraser.app` o
  Spotlight/Launchpad mostrarán la app duplicada (mismo bundle id). El
  `build.sh` la regenera cada vez.
- En el primer borrado dentro de Escritorio/Documentos/Descargas, macOS pide
  permiso TCC; en tests usá `/tmp`, que no está protegido.
