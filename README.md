# Permanent Eraser 3 — nativo Apple Silicon (M4)

Reescritura desde cero, en **Swift + AppKit**, del [Permanent Eraser de Edenwaith](https://github.com/edenwaith/Permanent-Eraser).
Borra archivos de forma segura **arrastrándolos al icono del Dock** (o a la
ventana de la app). Binario **arm64 nativo**, sin Rosetta, sin procesos externos.

## Descargar

Bajá el `.zip` más reciente desde [**Releases**](../../releases/latest),
descomprimilo y seguí los pasos de [Instalar y usar](#instalar-y-usar).
Cada push a `main` publica una build automática; los tags `v*` crean versiones estables.

## ¿Por qué una reescritura y no recompilar el original?

El PE original **no borra archivos por sí mismo**: lanza un proceso externo al
binario `srm` (secure remove) que venía **compilado solo para Intel** y que
además Apple eliminó de macOS. Sumado a APIs ya retiradas
(`AuthorizationExecuteWithPrivileges`/`STPrivilegedTask`), la librería `AGRegex`
y gestión manual de memoria (MRC), portarlo 1:1 era más trabajo y más frágil que
hacer un núcleo nuevo y limpio.

Esta versión hace la sobrescritura **dentro de la app, en Swift puro**:

- **Nativa arm64** para M-series (probado en M4 Pro / macOS 26).
- **Más eficiente**: en vez de lanzar un proceso `srm` por archivo, sobrescribe
  con buffers de 4 MiB en un hilo de fondo (`F_NOCACHE` para no ensuciar la
  caché, `F_FULLFSYNC` para forzar la escritura al medio). La UI nunca se traba.
- **Inteligente con SSD**: en discos internos (siempre SSD en Apple Silicon)
  hace **una sola pasada**, igual que decidía el original, porque reescribir N
  veces no aporta seguridad real y solo desgasta el disco (ver nota abajo).

## Funciones

- **Shredding real**: sobrescribe el contenido del archivo (con el patrón de
  cada pasada) y *después* lo desvincula. No es un `rm` pelado. Verificado:
  un archivo de 1 MB de `0xAB` queda en bytes aleatorios (solo ~0.4% coincide,
  el azar esperado de 1/256).
- Arrastrar **archivos o carpetas** al icono del Dock → borrado seguro.
- También: arrastrar a la ventana, **menú contextual del Finder** (clic derecho ›
  Servicios › **Borrar de forma segura**), o menú **Archivo › Abrir…**.
- Métodos de borrado (Preferencias): Rápido (1×), DoD 3×, **DoD 7× (predeterminado)**, Gutmann 35×.
- Toggle **"Optimizar para SSD (1 pasada)"**: activo por defecto; desactivalo para
  forzar todas las pasadas (shredding completo) también en SSD interno.
- Diálogo de confirmación con opción "no volver a preguntar".
- Barra de progreso, contador en el **badge del Dock** y sonido al terminar
  (el `Shredder.aiff` del original, recortado a 2,2 s y con −30% de volumen).
- Comportamiento "lanzador" como el PE clásico: si la app se abre por un drop
  al Dock o el menú contextual, borra, suena y **se cierra sola**; si ya estaba
  abierta, queda abierta.
- Borra carpetas recursivamente; los **enlaces simbólicos** se eliminan sin
  tocar su destino.
- Ícono propio (trituradora) generado con CoreGraphics ([Tools/MakeIcon.swift](Tools/MakeIcon.swift)).

## Compilar

Requiere Xcode (o las Command Line Tools) en un Mac Apple Silicon.

```bash
./build.sh
```

Genera `build/Permanent Eraser.app` (~1.5 MB), firmada ad-hoc.

## Instalar y usar

1. Copiá `Permanent Eraser.app` a `/Applications`.
2. Primer arranque: si Gatekeeper se queja (está firmada ad-hoc, sin cuenta de
   desarrollador), hacé **clic derecho › Abrir** una vez.
3. Arrastrá el icono de la app **al Dock**.
4. Arrastrá cualquier archivo o carpeta **sobre ese icono** → confirmá → borrado.

> En el primer borrado dentro de Escritorio/Documentos/Descargas, macOS puede
> pedir permiso de acceso a esa carpeta (TCC). Es normal; concedelo.

**Menú contextual**: aparece al hacer clic derecho sobre archivos en el Finder,
abajo de todo (directo o dentro del submenú **Servicios**), después de abrir la
app por primera vez. Si no aparece, activalo en **Ajustes del Sistema › Teclado ›
Funciones rápidas de teclado… › Servicios › Archivos y carpetas › Borrar de
forma segura**, o desde la terminal:

```bash
defaults write pbs NSServicesStatus -dict-add \
  "com.edenwaith.permanenteraser.swift - Borrar de forma segura - eraseFiles" \
  '{enabled_context_menu = 1; enabled_services_menu = 1; presentation_modes = {ContextMenu = 1; ServicesMenu = 1;};}'
killall pbs Finder
```

## Nota honesta sobre "borrado seguro" en SSD

En el SSD interno de un Mac Apple Silicon, sobrescribir un archivo **no**
garantiza destruir los bloques físicos originales: APFS es *copy-on-write* y el
SSD hace *wear-leveling*, así que las escrituras caen en bloques nuevos. Por eso
Apple retiró "Vaciar la papelera de forma segura" en OS X 10.11.

La protección real de tus datos en estos Macs es el **cifrado por hardware del
Secure Enclave + FileVault**: con FileVault activo, borrar el archivo (y que el
sistema descarte sus claves) es lo que lo vuelve irrecuperable. Por eso esta app
usa **1 pasada** en discos internos.

Las múltiples pasadas (DoD/Gutmann) **sí** son útiles en **HDD externos** y
medios magnéticos; ahí la app respeta el método que elijas en Preferencias.

## Estructura

```
Sources/
  main.swift                      Punto de entrada
  AppDelegate.swift               Eventos de apertura (drag-to-dock), menú, flujo, política de cierre
  MainWindowController.swift       Ventana, zona de arrastre, progreso
  PreferencesWindowController.swift  Preferencias
  ServiceProvider.swift           Menú contextual del Finder (NSServices)
  SecureEraser.swift              Motor de borrado (Swift puro, en background)
  EraseMethod.swift               Métodos y patrones de pasadas
  Preferences.swift               UserDefaults
Resources/                        Ícono propio + sonido del original (editado)
Tools/                            Generadores de ícono y de sonido (no van en la app)
Info.plist                        CFBundleDocumentTypes = public.item (acepta el drop) + NSServices
build.sh                          Compila + empaqueta + firma
tests/main.swift                  Arnés de prueba del motor de borrado
.github/workflows/release.yml     CI: compila, testea y publica releases
AGENTS.md                         Guía para trabajar en este repo con agentes de IA
```

## Licencia y créditos

**MIT** (ver [LICENSE](LICENSE)). Basado en
**[Permanent Eraser](https://github.com/edenwaith/Permanent-Eraser)** de
Chad Armstrong / Edenwaith, también MIT. De ese proyecto se reutiliza el sonido
de trituradora (editado); el ícono y todo el código de esta versión son nuevos.
Reescritura no oficial, sin afiliación con Edenwaith — mantiene el espíritu y
la experiencia de uso del original, modernizada y nativa para Apple Silicon.
