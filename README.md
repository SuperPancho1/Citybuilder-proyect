# Citybuilder | Guía de desarrollo

Citybuilder es un prototipo 2D en Godot para construir una ciudad a partir de su red vial. El primer objetivo jugable es trazar una calle recta o curva, conectarla con otra y ver sus carriles y aceras a la escala correcta.

**Estado de referencia** · [Commit 938e4ba](https://github.com/SuperPancho1/Citybuilder-proyect/commit/938e4ba) · Godot 4.7 · GDScript · GL Compatibility

La red de calles y su representación visual se desarrollan por separado. En esta versión se puede previsualizar un trazado y registrar sus conexiones. **Al terminar el trazado, la previsualización desaparece.** El generador activo aún no convierte los datos en una malla visible. El primer hito compartido es cerrar ese paso.

### Origen del proyecto

Empecé a aprender programación de forma autodidacta el 16 de enero. Este repositorio es mi espacio de desarrollo y mi copia de seguridad en la nube. El núcleo del proyecto es un grafo que permite construir rectas y curvas de Bézier y detectar cruces según la altura. Los niveles representan túneles, superficie y puentes. Su representación visual todavía está en desarrollo.

Estoy trabajando en el dibujo de calles con mallas 2D. Otra opción que podemos evaluar es enviar los triángulos directamente a `RenderingServer` y comparar el rendimiento con el de las mallas en la misma escena.

## 1. Abrir el proyecto

Cada persona necesita Git y Godot 4.7. Para trabajar sobre una copia nueva, abre una terminal en la carpeta donde quieras guardar el repositorio y ejecuta una sola vez el siguiente bloque.

```powershell
git clone https://github.com/SuperPancho1/Citybuilder-proyect.git
cd Citybuilder-proyect
```

1. En el gestor de proyectos de Godot, pulsa **Importar** y selecciona [citybuilder/project.godot](citybuilder/project.godot).
2. Espera a que Godot importe los SVG y registre las clases de GDScript.
3. Abre [Main.tscn](citybuilder/Scenes/Main.tscn) y ejecuta el proyecto con **F5** desde el editor.
4. Haz clic en la ventana del juego para que reciba las teclas. Deja abierto el panel **Salida** del editor.

La raíz de Git contiene este README. La raíz de Godot es la subcarpeta `citybuilder/`. Por eso `res://Scenes/Main.tscn` corresponde a `citybuilder/Scenes/Main.tscn` en Git. La carpeta `salud_build/` contiene archivos ajenos al juego y queda fuera del trabajo vial.

### Primera prueba en cinco minutos

1. Pulsa **F1**, haz clic en un punto y mueve el ratón. Debe aparecer una franja gris desde el origen hasta el cursor.
2. Haz clic lejos del origen. Busca «¡Calle recta creada!» en **Salida**. Para comprobar la creación real, coloca un punto de interrupción en `register_segment_in_chunks()` y examina `seg.points` y `roads`. El mensaje por sí solo no comprueba la geometría.
3. Pulsa **F2**. Marca el origen, coloca el punto de control a un lado y mueve el cursor. Debes ver una curva naranja y un punto de control cian. El tercer clic fija el destino.
4. Inicia otro trazado y pulsa el botón derecho. La vista previa debe desaparecer y la herramienta debe seguir disponible.

Si la pantalla está vacía al arrancar, comienza por el paso 1. Si tampoco aparece la vista previa, revisa el foco de la ventana, la escena principal y los errores del depurador. Las calles se mantienen en memoria durante la partida. Esta versión no incluye guardado de ciudades.

## 2. Controles dentro del juego

| Entrada | Acción |
|---|---|
| F1 | Recta con dos clics, origen y destino |
| F2 | Curva con tres clics, origen, control y destino |
| F3 y clic izquierdo | Eliminar el segmento cercano al cursor |
| F4 | Cancelar el trazado y dejar la herramienta inactiva. F1 o F2 la reactivan |
| Clic derecho | Reiniciar el trazo sin cambiar de herramienta |
| F5 / F6 | Seleccionar DEBUG1 / DEBUG2 para los próximos segmentos |
| R / F | Subir o bajar un nivel entre −15 y 15 |
| WASD o flechas | Desplazar la cámara |
| Rueda | Acercar o alejar manteniendo el punto bajo el cursor |
| Botón central y arrastre | Desplazar la vista con el ratón |

F5 y F6 también son atajos del editor. Para cambiar de perfil, asegúrate de que el juego tenga el foco.

## 3. Dónde se hace cada cosa

```text
Main (Node2D)
├── GraphManager (Node2D)
│   └── RoadMeshGenerator (Node2D)
└── CityCamera (Camera2D)
```

| Archivo | Responsabilidad |
|---|---|
| [Main.tscn](citybuilder/Scenes/Main.tscn) | Reúne el gestor y la cámara. El script main.gd aún está vacío de lógica |
| [GraphManager.tscn](citybuilder/Scenes/GraphManager.tscn) | Conecta el nodo del grafo con el generador activo |
| [graph_manager.gd](citybuilder/Scenes/graph_manager.gd) | Herramientas, selección, trazado, conexiones, cruces, borrado, altura y vista previa |
| [RoadMesh_Generator.gd](citybuilder/Scenes/RoadMesh_Generator.gd) | Calcula bordes, triángulos y distancias. Recibe cambios de la red |
| [RoadMeshGenerator(save).gd](citybuilder/Scenes/RoadMeshGenerator%28save%29.gd) | Versión anterior de referencia con más funciones de dibujo. La escena no la ejecuta |
| [CityCamera.gd](citybuilder/Scenes/CityCamera.gd) | Movimiento y zoom entre 0,125 y 4 |
| [RoadTextures](citybuilder/Resources/RoadTextures/) | Texturas SVG y ajustes de importación |

**Para depurar una calle que desaparece**, comprueba primero si el segmento existe en `GraphManager.roads`. Si existe, sigue la señal `road_geometry_changed` hasta `mark_road_changed()`. Si falta, revisa el trazado, los ajustes de posición y la división de segmentos.

## 4. Cómo se representa una calle

Los cuatro tipos principales heredan de `Resource`. Una carretera curva puede tener muchos puntos intermedios sin crear un nodo de la red por cada muestra.

| Recurso | Qué representa | Datos que conviene inspeccionar |
|---|---|---|
| [RoadNode](citybuilder/Resources/RoadNode.gd) | Extremo o unión de calles | `id`, `pos`, `height`, `roads` y `conections`, escrito así en el código |
| [RoadSegment](citybuilder/Resources/RoadSegment.gd) | Tramo entre dos nodos | `start`, `end`, `points` ordenados, `profile` y pendiente `flat` o `ramp` |
| [RoadProfile](citybuilder/Resources/RoadProfile.gd) | Sección transversal completa | `profile` ordena las franjas. `width` suma sus anchos en metros |
| [RoadPart](citybuilder/Resources/RoadPart.gd) | Una franja, por ejemplo acera, carril o mediana | Tipo, anchura, velocidad, sentido, textura y material |

### Ejemplo para entender la escala

El perfil inicial [DEBUG2](citybuilder/debug/debug_road_profile2.tres) tiene esta distribución.

```text
| acera 1,5 m | carril 2,5 m | carril 2,5 m | acera 1,5 m |
|    24 px    |     40 px    |     40 px    |    24 px    |
```

En total son **8 m o 128 px**. Los dos carriles comparten el mismo subrecurso y ambos tienen sentido BACKWARD. Las aceras también comparten recurso. Si quieres editar un solo carril, haz único su recurso antes de cambiarlo. La anchura en píxeles del mundo se mantiene al cambiar el zoom.

[DEBUG1](citybuilder/debug/debug_road_profile.tres) combina diez franjas, entre ellas carriles bici, bus, tranvía y mediana. Sirve para descubrir errores de orden o acumulación de anchos. Para experimentar, duplica un perfil en Godot, modifica las franjas y asígnalo a `profile_one` o `profile_two` en GraphManager. Acuerda primero con tu compañero quién editará la escena.

## 5. Del clic al grafo

1. `_unhandled_input()` selecciona la herramienta y `handle_left_click()` delega el clic. `_draw()` muestra el trazado provisional usando el ancho del perfil.
2. `get_or_create_node()` resuelve los extremos. El umbral de ajuste `SNAP_DIST` es 24 px, equivalente a 1,5 m. Al probar un cruce, separa los extremos más de esa distancia para evitar un ajuste accidental.
3. `make_straight_roads()` y `make_curve_roads()` preparan el recorrido. La curva se aproxima con una sucesión de puntos de una Bézier cuadrática.
4. `get_roads_in_bounding_box()` busca candidatos. `detect_junctions()` examina las coincidencias y `split_segment_at_points()` divide los tramos cuando corresponde. Las alturas importan. El detector omite las rampas existentes como candidatas.
5. `create_segment()` asigna un ID, registra la vía en `roads` y en sus dos extremos, y conecta sus nodos en `AStar2D`. La conexión actual es bidireccional. El sentido de cada carril todavía no gobierna las rutas.
6. `register_segment_in_chunks()` incluye el ID en las zonas espaciales que cubre el segmento y emite `road_geometry_changed`. Cada zona o *chunk* mide 8192 px de lado, equivalentes a 512 m.
7. `delete_segment()` retira la vía de los chunks, las conexiones y el grafo. También elimina los extremos que quedan sin vías. La baja emite la señal antes de quitar el ID de `roads`, un detalle importante al actualizar el dibujo.

El índice espacial ya ayuda a buscar segmentos. La agrupación de las mallas por zona sigue pendiente en el generador activo. También existe `visible_height_changed`, pero su conexión visual está comentada.

## 6. Del grafo a la malla

### Lo que ya calcula el generador

- `create_road_geometry(seg)` recorre el perfil desde la mitad del ancho total. Para cada franja desplaza el eje en la dirección perpendicular y guarda sus dos bordes. En puntos interiores promedia las direcciones de entrada y salida.
- `create_indices(n)` conecta cada par de secciones consecutivas con dos triángulos. Para `n` puntos centrales hay `2n` vértices por franja, `2(n − 1)` triángulos y `6(n − 1)` índices.
- `create_distances(points)` acumula las distancias del eje en píxeles desde cero. La misma tabla sirve para todas las franjas del segmento.

Para tres puntos centrales, los dos bordes se almacenan por separado.

```text
0 ───── 1 ───── 2     primer borde
│     ╱ │     ╱ │
3 ───── 4 ───── 5     segundo borde
```

El primer cuadrilátero usa los triángulos `[0, 1, 3]` y `[1, 4, 3]`. Un índice identifica la posición y su UV. Así se puede reutilizar el mismo conjunto de índices al cambiar de textura.

### Próximo paso compartido · UV y dibujo persistente

La escala acordada para las texturas base es **6 m por repetición**. Con 16 px por metro, `tile_length` vale 96 px. La escena permite ajustar `texture_tile_meters`. Las UV indican qué punto de la imagen corresponde a cada vértice.

| Punto del eje | Distancia | UV del borde i | UV del borde n + i |
|---|---:|---|---|
| 0 | 0 px | (0, 0) | (1, 0) |
| 1 | 48 px | (0, 0.5) | (1, 0.5) |
| 2 | 192 px | (0, 2) | (1, 2) |

El valor U recorre el ancho de cada franja. V se calcula dividiendo la distancia acumulada por `tile_length`. Conserva los valores mayores de uno para que Godot interpole el recorrido y repita la textura. Usar la distancia del eje mantiene alineadas las franjas, aunque los bordes de una curva cerrada pueden mostrar estiramiento.

**Secuencia de implementación propuesta**

1. Validar que haya perfil y al menos dos puntos distintos. Depurar puntos consecutivos duplicados antes de calcular todos los arrays.
2. Calcular distancias, índices y UV una vez por segmento cuando todas las franjas compartan orientación y escala.
3. Para cada franja, combinar posiciones, UV e índices en un `ArrayMesh` 2D. Mostrarlo con `MeshInstance2D` y la textura del tipo correspondiente. El primer hito puede usar el material predeterminado.
4. Completar `mark_road_changed()`. Actualmente marca IDs y activa `rebuild_scheduled`, pero falta programar la reconstrucción. Procesar al final de la operación permite consultar el estado definitivo de `roads` y retirar las mallas de IDs borrados.
5. Cuando funcione una calle aislada, abordar cruces visuales, visibilidad por altura y agrupación por chunk. Para la señalización especial se ha planteado usar shaders más adelante.

## 7. Cómo dividir el trabajo entre dos personas

| Frente propuesto | Primera entrega | Cómo comprobarla |
|---|---|---|
| A · Dibujo | UV y primera malla persistente en RoadMesh_Generator.gd | Una recta de 192 px con DEBUG2 mide 128 px de ancho y repite dos veces la imagen de cada franja |
| B · Red | Comprobar rectas, curvas, cruces y borrado en graph_manager.gd | Un cruce interior a igual altura tiene un nodo central compartido. Al borrar una rama, su ID desaparece de la red y los chunks |

El acuerdo entre ambos módulos es `RoadSegment`. El grafo entrega puntos ordenados en píxeles, perfil en metros, extremos e ID. El dibujo consulta esos datos y mantiene sus objetos visuales por ID. Antes de cambiar unidades, nombres de campos o señales, actualizad juntos el ejemplo de prueba.

### Flujo de Git sugerido

Cada persona trabaja desde su propia copia. Quien tenga permiso de escritura puede subir una rama al repositorio. Si solo tiene permiso de lectura, puede trabajar desde un fork y abrir una propuesta de cambios desde allí.

Desde la raíz del repositorio y con el trabajo anterior guardado, actualiza la rama principal y crea una rama para tu tarea.

```powershell
git status
git switch main
git pull --ff-only origin main
git switch -c feature/uv-carreteras
```

Para la segunda persona, un nombre posible es `feature/pruebas-cruces`. Al terminar, revisa los cambios y añade solo los archivos de tu tarea. Este ejemplo corresponde a la primera persona.

```powershell
git diff
git add -- citybuilder/Scenes/RoadMesh_Generator.gd
git diff --cached
git commit -m "Genera las UV de las franjas a partir de la distancia"
git push -u origin feature/uv-carreteras
```

En GitHub, abre un *pull request* hacia `main`. Explica qué cambió, cómo probarlo y qué queda pendiente. El compañero puede repetir la prueba y revisar el cambio antes de integrarlo.

- Usad tabulaciones en GDScript y respetad las mayúsculas de las rutas.
- Coordinad la edición de `.tscn`, `.tres` y `project.godot` para evitar conflictos de recursos.
- Conservad los `.uid` y los ajustes `.import` asociados a recursos añadidos. Dejad fuera la caché `.godot/` y los temporales `.tmp`.
- Si cambia la escala, revisad la geometría y la previsualización con el mismo perfil.

## 8. Pruebas para revisar cada entrega

| Caso | Qué observar | Cuándo comprobarlo |
|---|---|---|
| Recta y curva | Vista previa, cancelación y mensajes del editor | Desde la versión de referencia |
| Perfil DEBUG2 | Cuatro franjas de 24, 40, 40 y 24 px | Al generar los vértices |
| Puntos (0,0), (48,0), (48,64) | Distancias [0,48,112], 6 vértices y 12 índices por franja | Al probar geometría y distancias |
| Recta de 192 px | V final igual a 2 y textura visible al terminar | Al integrar las UV y la malla |
| Cruce y borrado | Revisar IDs en `roads`, extremos y chunks. Después comprobar que no queden imágenes antiguas | Grafo hoy, dibujo al completar la actualización |
| Dos vías a alturas distintas | Comprobar que un cruce en pantalla no las conecte por error | Al revisar alturas y cruces |
| Tramo que cruza el límite de 8192 px | Consultarlo desde ambos lados y comprobar que el borrado limpia ambas zonas | Al revisar el índice espacial |

Estos casos son criterios de prueba manual. Si aparece un fallo, anotad el perfil, la altura, el orden de clics y el resultado esperado. Con esos datos el compañero podrá reproducirlo en su rama.
