# Forgeward · Addon

Guía para WoW Forever 1.60.1 en español e inglés. Calcula rutas de misiones dentro del juego y reúne información sobre mazmorras y oficios. Puedes usarla sin IA y sin el [Companion de Windows](https://github.com/SergioGMR/Forgeward-Companion).

## Instalación manual

1. Cierra el juego y guarda una copia de `WTF` e `Interface/AddOns`.
2. Para la primera instalación, extrae el ZIP **Addon** en `_forever_/Interface/AddOns`. Para actualizar una instalación manual completa, combina las carpetas del ZIP **Addon-Update** con las existentes. Conserva los nombres internos `ForeverLevelAI*` por compatibilidad.
3. Activa Forgeward en la selección de personajes y abre la guía con `/fw`. Usa `/fw ajustes` para configurar el HUD.

Consulta la [guía de instalación](docs/INSTALACION.txt) para ver más opciones.

## Construcción y pruebas

El directorio `addon/` incluye los módulos Lua, los catálogos preparados, las traducciones y los recursos. Para generar los paquetes usa Node.js 22.13 o superior y pnpm.

```sh
pnpm install --frozen-lockfile
pnpm test
```

La prueba genera los archivos de `dist/` y comprueba la instalación inicial y la actualización. Para generar solo los paquetes usa `pnpm build`.

| Paquete | Uso |
| --- | --- |
| Addon | Instalación manual completa con buzón vacío |
| Addon-Update | Actualización manual que conserva el contenido del buzón |
| CurseForge | 11 módulos gestionados por CurseForge |
| Companion-Sync | Buzón opcional para instalaciones sin `ForeverLevelAI_Sync` |

El ZIP para CurseForge se genera mediante una lista explícita de archivos. Mantén fuera de los paquetes cualquier dato de jugador, credencial o configuración local.

## Web de Forgeward

Abre [site/index.html](site/index.html) en un navegador para revisar el diseño. La página es estática y el parámetro `?lang=en` abre la versión inglesa.

Para activar las descargas, genera primero los paquetes de este proyecto y los de Windows de la misma versión. Con los dos repositorios en carpetas hermanas, ejecuta desde aquí:

```sh
node scripts/prepare-site.mjs
```

Si usas otra ubicación, pasa la ruta al directorio `dist` del Companion como primer argumento. El script comprueba los cinco SHA-256, prepara `site/downloads/` y genera `dist/Forgeward-Web-<versión>.zip`. El ZIP contiene la web completa con `index.html` en la raíz. Los binarios quedan fuera de Git. Al cambiar de versión revisa los enlaces y tamaños de `site/app.js`.

Las imágenes del addon muestran una versión anterior. Las capturas del Companion usan datos de ejemplo. Los recursos y las fuentes se sirven localmente.

## Licencia

[GPLv3](LICENSE) o posterior. Consulta los [créditos](NOTICE.md) y la [licencia de Manrope](site/assets/OFL.txt).

