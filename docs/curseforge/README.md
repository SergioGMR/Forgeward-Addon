# Publicar Forgeward 0.1.0

**Sube únicamente Forgeward-0.1.0-CurseForge.zip como archivo del proyecto.** El kit de publicación agrupa los materiales para el autor. No lo instales en WoW.

| Campo | Valor sugerido |
|---|---|
| Nombre | Forgeward |
| Identificador | forgeward (pendiente de reserva) |
| Juego | World of Warcraft · Forever 1.60.1 · Interface 16001 |
| Categoría principal | Quests & Leveling |
| Secundarias | Map & Minimap, Professions, Dungeons & Raids |
| Licencia del paquete | GNU GPL v3 |
| Canal inicial | Beta, mientras se valida V5 en juego |
| Logo | Forgeward-400.png |
| Descripción | Description.md, desde English hasta los créditos |
| Cambios | Changelog.md |

**Summary**

Plan a quest route, prepare for dungeons, compare gear and turn recipes into shopping lists in WoW Forever.

**Resumen**

Planifica rutas de misiones, prepara mazmorras, compara equipo y convierte recetas en listas de compra en WoW Forever.

## Galería

Las tres imágenes son recortes de capturas reales de una versión anterior, con cabecera bilingüe y logotipo generado con IA. La interfaz actual puede variar. No contienen personajes de prueba presentados como datos verificados.

1. 01-route.jpg — Quest queue and XP per hour / Cola de misiones y experiencia por hora.
2. 02-arrow.jpg — Objective distance and direction / Distancia y dirección del objetivo.
3. 03-flight.jpg — Flight progress / Progreso del vuelo.

## Instalación y actualizaciones

El ZIP de CurseForge contiene 11 carpetas. El jugador puede usar las rutas, las mazmorras, el equipo y las profesiones sin instalar nada más. No cambies los nombres internos ForeverLevelAI ni los identificadores de SavedVariables.

- Para usar el buzón opcional, con el juego cerrado, extrae el ZIP Companion-Sync en Interface\AddOns **solo si no existe ForeverLevelAI_Sync**. Si ya existe, conserva la carpeta completa. Este ZIP inicializa Data.lua y podría sobrescribir un buzón existente.
- Para instalaciones manuales completas, Addon.zip incluye las 12 carpetas. Sobre una instalación manual completa usa Addon-Update.zip en modo combinar, sin borrar archivos. No mezcles métodos de actualización.
- Para pasar al gestor, cierra el juego y guarda una copia de WTF y AddOns. Conserva ForeverLevelAI_Sync por separado. Instala el proyecto desde el gestor y verifica que detecta Forgeward, sin duplicados. Evita editar los archivos gestionados.
- En cada versión, actualiza la versión del proyecto y los manifiestos de forma coherente. Ejecuta `node scripts/release.mjs --addon` y `node scripts/verify-addon-v5.mjs`. Publica el ZIP CurseForge en el mismo proyecto y selecciona la versión de Forever correspondiente. Las actualizaciones dependen de la configuración del jugador y del canal elegido.
- Pendiente de prueba real tras publicar dos versiones en el gestor. Verifica una instalación limpia, abre /fw, cambia un ajuste, haz /reload y comprueba que persiste. Repite con el buzón opcional después de una escritura del Companion y una actualización. Comprueba que Data.lua permanece intacto y que el proyecto sigue sin marcarse como modificado.

Forgeward Companion para Windows se distribuye aparte. No se incluyen ejecutables en el ZIP de CurseForge.

[Guía de publicación](https://support.curseforge.com/support/solutions/articles/9000199552-overview-of-the-project-submission-page) · [Actualizaciones y archivos modificados](https://support.curseforge.com/support/solutions/articles/9000198422-faq-and-troubleshooting)
