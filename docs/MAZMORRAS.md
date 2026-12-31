# Preparar una mazmorra en FLAI

Abre **Preparar mazmorra** desde la barra lateral o escribe `/flai mazmorras`. El índice ofrece 35 opciones contando las alas. **En diario** muestra las que tienen misiones aceptadas y **Mi nivel** aplica el intervalo orientativo de cada una. Puedes buscar por nombre en español o inglés con Ctrl+K. `/flai zf` conserva el acceso directo a Zul’Farrak.

## Cómo leer el plan

El recuento y la recogida omiten las misiones nuevas si al personaje le falta el oficio o el rango necesario. Por ejemplo, la misión `#4083` de Profundidades de Roca Negra requiere Minería 230. Una vez aceptada o entregada, sigue figurando aunque dejes el oficio. Con **Ctrl+K** puedes consultar el requisito por identificador.

| Estado | Qué significa |
| --- | --- |
| En diario, azul | El personaje ha aceptado la misión y todavía tiene objetivos pendientes. |
| Entregar, dorado | Los objetivos están completos. La misión sigue en el diario. |
| Entregada, verde | El juego ha confirmado la entrega. La fila se conserva al final y puedes ocultarla sin alterar el recuento. |
| Comprobar | FLAI conoce la misión pero aún no ha visto la oferta. Puede faltar una condición del servidor. |
| Falta previa | Abre la fila para ver la cadena. Si hay alternativas, basta una de las indicadas. |
| En espera | Usaste **No me la dan**. Al volver a ver la oferta o aceptar la misión, el personaje recupera la opción. |
| Excluida | Se mantiene fuera de la ruta hasta que la restaures en **Ruta → Evitar**. |

**Recogida** agrupa en una parada las misiones que comparten la misma previa. **Misiones** muestra cada etapa por separado. El banderín filtra las exclusivas de tu facción. **Entregas** muestra solo lo que está listo para entregar. Las misiones de varias alas conservan el mismo progreso por ID. Los contadores son por mazmorra o ala, de modo que no se deben sumar para calcular el total de misiones del personaje.

**Mapa** identifica la zona, las coordenadas y, cuando procede, el acceso exterior. En algunos casos todavía tendrás que atravesar una cueva, entrar en un edificio o abrir una puerta. **Botín** permite comparar el equipo registrado para cada fuente con tu personaje y su rama. Que un PNJ tenga botín registrado no significa que sea un jefe.

Al entrar, FLAI retira la flecha de esa entrada y conserva los destinos ajenos. Cuando varias alas comparten instancia, el índice las coloca primero. Si aún no has elegido un ala y FLAI no ha reconocido un PNJ exclusivo durante esta visita, puedes elegirla desde el índice. **Ruta → Historial** distingue las nuevas pausas de las exclusiones, las restauraciones manuales y las reactivaciones automáticas.

## Qué datos se utilizan

- Los nueve destinos nuevos y sus intervalos proceden de la [guía de Blizzard en castellano](https://worldofwarcraft.blizzard.com/es-es/news/24301455). Para el conjunto de mazmorras y la separación por alas se consultó el [índice de Icy Veins](https://www.icy-veins.com/wow-forever/dungeons-overview). Los intervalos sirven para ordenar y filtrar, sin imponer un requisito de entrada.
- Las misiones, restricciones de raza, clase y facción, previas, objetivos y ubicaciones salen de [Polestar forever-db](https://github.com/fitzforge/polestar/tree/39d1f85f3148a91fd192e260e40a9327a10eb89a/forever-db), versión 2026.12.1, a través de `data/forever-compendium.json`. Se excluyen plantillas y ejemplos. El catálogo incluye también pasos exteriores y entregas de cadenas asociadas. La separación por alas usa el ID de cada objetivo y relaciones revisadas, como las [misiones del Monasterio Escarlata](https://www.zockify.com/forever/dungeons/scarlet-monastery/).
- Las relaciones entre PNJ y objetos proceden de [WoWSims Forever](https://github.com/wowsims/forever/blob/fe8d17ea5a0b20e7a240739cdeaef6c820d7e201/assets/database/db.json) a través de `data/forever-gear.json`. En Zul’Farrak se conservan las 38 parejas contrastadas del catálogo anterior. Las licencias y versiones figuran en [NOTICE.md](../NOTICE.md).
- Las coordenadas de aproximación se contrastaron con las [entradas de Forever](https://wowforever.vi.ki/new-dungeon-entrance-locations) y las [entradas clásicas](https://shokadezz.com/wow-classic-era/answers/dungeon-entrances-and-locations). Se distingue el [acceso a Montaña Roca Negra](https://theforeverguides.com/zones/blackrock-mountain/) de sus portales interiores. En [Dalaran](https://www.warcrafttavern.com/forever/guides/city-of-dalaran/) se señala la reja exterior y se advierte del acceso por las cloacas. Son referencias orientativas.
- [Attune](https://www.curseforge.com/wow/addons/attune) sirvió como referencia visual para la progresión. El estado lo proporcionan el diario, las marcas de entrega del cliente y los eventos observados. El plan funciona sin Attune, otros addons de datos, el Companion o un servicio de IA.

## Verificación y límites

`scripts/instance-index.mjs` separa el identificador de instancia, el área de botín, la categoría de misión y el mapa exterior. Una clave de ala distingue las secciones que comparten instancia. `node scripts/catalog-index.mjs --check` comprueba la generación de `addon/ForeverLevelAI/Data/Catalog.lua` con los datos locales. El índice contiene 429 misiones distintas y 1.377 relaciones de botín correspondientes a 305 PNJ.

La selección general solo lee los identificadores y restricciones. Al elegir una mazmorra se solicitan las fichas necesarias al compendio. Los nombres se resuelven en el cliente y pueden mostrar un identificador mientras se cargan. Las fuentes pueden omitir una condición de profesión, un evento o una restricción del servidor. **Comprobar** evita afirmar que una oferta está disponible sin haberla observado.

La flecha y el minimapa indican una dirección en línea recta. Los segmentos se interrumpen al faltar un punto. Los encuentros interiores solo se dibujan si el cliente ofrece un plano compatible y el personaje ha observado su ubicación. Todas las decisiones de movimiento, aceptación, entrega y uso de objetos corresponden al jugador.

Las pruebas de `packages/wow-lua-harness/test/ui/all-dungeons.test.ts` recorren las 35 opciones con el compendio empaquetado. Las de `quest-wait.test.ts` y `minimap-route.test.ts` verifican la pausa, la restauración y el dibujo de la ruta. Para una revisión visual, compara las cifras del índice con la ficha y comprueba que **Ocultar entregadas** deja intacto el contador. Una prueba del panel no verifica físicamente cada portal ni cada requisito de misión.
