# Port de ZinjaI a macOS ARM64 (Apple Silicon)

Este fork parte del código fuente oficial de ZinjaI (snapshot `zinjai-src-20191006`)
para compilarlo y empaquetarlo de forma nativa en Macs Apple Silicon (M1/M2/M3/M4/M5)
y versiones recientes de macOS (**macOS 26 Tahoe** y **macOS 27 Golden Gate**).

## Por qué no compilaba el código original

1. El código original apuntaba a **wxWidgets 2.8 en modo ANSI** sobre **Carbon**, API eliminada de macOS hace años y sin soporte de 64 bits / ARM64.
2. `src_extras/Makefile.mac` usaba `i686-apple-darwin8-g++` (OS X 10.4 Intel).
3. `parser/Makefile.mac` usaba `-s` en el linker (opción obsoleta en `ld` de Apple).
4. 119 archivos fuente y diccionarios de idioma estaban codificados en **ISO-8859-1**, incompatible con Apple Clang + wxWidgets 3.x Unicode.
5. `src/Language.h` convertía cadenas usando `MacRoman` (`wxCSConv("MAC")`), lo cual rompe UTF-8 en wxWidgets 3.x.
6. Varios archivos de `parser/` dependían de declaraciones implícitas de C89 y definiciones duplicadas (`Paf_Word`), que son errores en Clang moderno (`-Wimplicit-function-declaration`, `-fno-common`).
7. Varios archivos de `src/` usaban APIs/tipos de wxWidgets 2.8 incompatibles con wxWidgets 3.2/3.3 (`wxChar` inicializado con literales estrechos, buffers de socket como `wxChar`, `wxNO_3D`, `wxST_SIZEGRIP`, `wxMODERN`/`wxNORMAL`, `wxTRANSPARENT`, `wxFONTFLAG_ITALIC`).

## Qué se cambió

1. **Makefiles (`src/`, `parser/`, `src_extras/`, `complement/`, `img_viewer/`)**:
   - Actualizados a `clang` / `clang++` con `-std=c++14`.
   - Corregido `wx-config --cxxflags` (sin lista de librerías) y `$(shell ...)`.
   - Eliminado `-s` de `parser/Makefile.mac`.
   - Directorios creados con `mkdir -p` y dependencias *order-only* para soportar `make -j`.
2. **Codificación UTF-8**: 119 archivos (`.cpp`, `.h`, `.c`, `.hpp` y `lang/*.pre`) convertidos limpiamente de ISO-8859-1 a UTF-8.
3. **`src/Language.h` / `src/Language.cpp`**: desactivada la conversión `MacRoman` cuando se compila con wxWidgets 3.x (`wxCHECK_VERSION(3, 0, 0)`).
4. **Compatibilidad Clang / C99-C11 en `parser/`**:
   - Headers `<stdio.h>`, `<stdlib.h>`, `<string.h>`, `<ctype.h>` y prototipo `f_ReadFile` añadidos donde faltaban.
   - `Paf_Word` declarado `extern` en `parser/cpp/cpplib/macro.c` para `-fno-common`.
5. **Compatibilidad `src_extras/`**: añadidos `<unistd.h>` y `<cstdlib>` en `mac-terminal-wrapper.cpp`.
6. **Compatibilidad wxWidgets 3.2 / 3.3 en `src/`**:
   - `mxSource.cpp`: `s_reserved_keywords`, `s_types_keywords`, `s_doxygen_keywords` → `const char*`.
   - `ShareManager.h` / `ShareManager.cpp`: buffers de socket `char` en vez de `wxChar`.
   - `mxUtils.cpp`: `doce` → `char[]`.
   - `mxOSD.cpp`: eliminado `wxNO_3D`.
   - `mxStatusBar.h`: `wxST_SIZEGRIP` → `wxSTB_SIZEGRIP`.
   - `ConfigManager.cpp`, `mxSourceBase.cpp`, `mxCalltip.cpp`, `mxColoursEditor.cpp`: enums `wxFONTFAMILY_MODERN`, `wxFONTSTYLE_NORMAL`/`wxFONTSTYLE_ITALIC`, `wxFONTWEIGHT_NORMAL`.
   - `mxFlowCanvas.cpp`: `wxTRANSPARENT` → `wxBRUSHSTYLE_TRANSPARENT`.
7. **Empaquetado nativo (`scripts/package-macos-app.sh`)**:
   - Genera un bundle `ZinjaI.app` completo con `Info.plist`, icono `ZinjaI.icns`, todos los recursos y binarios auxiliares.
   - Empaqueta librerías dinámicas (wxWidgets) con `dylibbundler` usando `@rpath`.
   - Firma el bundle en modo *ad-hoc* (`codesign --force --deep --sign -`), obligatorio en Apple Silicon.
   - Crea un instalador `ZinjaI-<version>-macOS-<os>-arm64.dmg` comprimido con acceso directo a `/Applications`.
8. **CI/CD (`.github/workflows/build-macos-arm64.yml`)**:
   - Actualizado desde `macos-14` (retirado en noviembre de 2026) a matriz `[macos-26, xcode-27]` (**macOS 26 Tahoe** y **macOS 27 Golden Gate**, ambos ARM64 nativos).

## Cómo compilar y empaquetar localmente en Mac (Apple Silicon)

```bash
brew install wxwidgets dylibbundler
make -j$(sysctl -n hw.ncpu) mac
./scripts/package-macos-app.sh
```

El instalador queda en `dist/ZinjaI-*.dmg`.

> **Nota sobre Gatekeeper:** al ser firma *ad-hoc* (sin certificado Apple Developer de pago), la primera vez que abras `ZinjaI.app` descargado de Internet puede ser necesario quitar la cuarentena:
> ```bash
> xattr -cr /Applications/ZinjaI.app
> ```
> **Nota sobre depuración:** macOS moderno incluye `clang` y `lldb` en lugar de `gdb` (que ya no tiene soporte oficial en Apple Silicon). Compilar y ejecutar programas funciona con Apple Clang de Xcode Command Line Tools.

## Estado de verificación

- `parser/Makefile.mac` (`cbrowser.bin`): **verificado** compilando y enlazando con `clang` 18 (sin errores).
- `src_extras/` (`mac-terminal-wrapper.bin`, `runner.bin`, `updatem.bin`, `complement_wrap.bin`): **verificados** compilando con `clang++ -std=c++14` (sin errores).
- `src/` y el empaquetado `.app`/`.dmg`: listos para compilar y verificar en los runners ARM64 de GitHub Actions (`macos-26` y `xcode-27`) en cuanto se suban estos cambios al repositorio.
