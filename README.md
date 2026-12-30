# RaimkUI

**Español** · [English](README.en.md)

Addon en Lua que refina la interfaz de **World of Warcraft Retail**. Cada función tiene su propio interruptor, y al apagarla vuelve el aspecto original de Blizzard.

![Portada de RaimkUI](docs/img/portada.jpg)

**[Descargar en CurseForge](https://www.curseforge.com/wow/addons/raimkui)**

## Qué hace

- **Bordes y barras de acción**, con barras que se desvanecen cuando no se usan.
- **Modo oscuro** para marcos, ventanas, bolsas, minimapa y chat.
- **Ventana de personaje** con nivel de objeto, gemas y encantamientos, y aviso de los que faltan.
- **Teletransportes de Mítica+** desde los iconos de las mazmorras.
- **Marcos de unidad** con colores de clase y opciones de visibilidad.
- **Perfiles** por personaje.

| Interfaz completa | Opciones |
|---|---|
| ![Interfaz completa](docs/img/interfaz.jpg) | ![Opciones](docs/img/opciones.jpg) |

## Tecnologías

| Tecnología | Para qué la uso |
|---|---|
| **Lua** y la API de World of Warcraft | Todo el addon, unas 6.300 líneas |
| **Claude** (IA de Anthropic) | Asistente para programar y documentar |
| **CurseForge** | Publicar las versiones |

## Aspectos técnicos

- **Modular:** cada función vive en su propio archivo dentro de `Modules/`.
- **Restricciones de combate:** los cambios en marcos protegidos esperan a que termine el combate.
- **Convivencia con otros addons:** los botones de acción se dejan a Masque, ElvUI, Bartender4 o Dominos si están cargados.

## Cómo uso la IA

He desarrollado este addon con **Claude**, la IA de Anthropic, como asistente de programación:

- **Yo decido** qué hace cada función y qué aspecto tiene, y pruebo las versiones dentro del juego.
- **Claude me ayuda** a escribir y revisar el código y la documentación.
- **Compruebo el resultado** dentro del juego, porque el código hecho con IA también falla.

## Estructura

```
RaimkUI.lua    Arranque y registro de módulos
Locale.lua     Textos según el idioma del juego
Profiles.lua   Perfiles
Options.lua    Ventana de opciones
Modules/       Un archivo por función
media/         Texturas
```

## Instalación

Copia el repositorio en `World of Warcraft/_retail_/Interface/AddOns/RaimkUI`, reinicia el juego y abre las opciones con `/rui`.

## Más información

[Guía del addon (en inglés)](docs/GUIDE.md) · [Historial de cambios](CHANGELOG.md)

## Licencia

© 2026 RaimkEU. Todos los derechos reservados. El código se publica solo para consulta: no se permite copiarlo, redistribuirlo ni publicar versiones modificadas sin permiso escrito. Términos completos en [LICENSE.txt](LICENSE.txt). World of Warcraft y su material gráfico pertenecen a Blizzard Entertainment.
