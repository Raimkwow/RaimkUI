# RaimkUI

[Español](README.md) · **English**

Lua addon that refines the **World of Warcraft Retail** interface. Every feature has its own switch, and turning it off brings Blizzard's original look back.

![RaimkUI cover](docs/img/portada.jpg)

**[Download on CurseForge](https://www.curseforge.com/wow/addons/raimkui)**

## What it does

- **Borders and action bars**, with bars that fade when not in use.
- **Dark Mode** for frames, windows, bags, minimap and chat.
- **Character window** with item level, gems and enchants, and a warning for missing ones.
- **Mythic+ teleports** from the dungeon icons.
- **Unit frames** with class colors and visibility options.
- **Profiles** per character.

| Full interface | Options |
|---|---|
| ![Full interface](docs/img/interfaz.jpg) | ![Options](docs/img/opciones.jpg) |

## Technologies

| Technology | What I use it for |
|---|---|
| **Lua** and the World of Warcraft API | The whole addon, about 6,300 lines |
| **Claude** (Anthropic's AI) | Assistant for coding and documentation |
| **CurseForge** | Publishing the releases |

## Technical notes

- **Modular:** each feature lives in its own file inside `Modules/`.
- **Combat restrictions:** changes to protected frames wait until combat ends.
- **Works alongside other addons:** action buttons are left to Masque, ElvUI, Bartender4 or Dominos when they are loaded.

## How I use AI

I developed this addon with **Claude**, Anthropic's AI, as a programming assistant:

- **I decide** what each feature does and how it looks, and I test the versions in the game.
- **Claude helps me** write and review the code and the documentation.
- **I check the result** in the game, because AI-written code fails too.

## Structure

```
RaimkUI.lua    Startup and module registration
Locale.lua     Texts in the game's language
Profiles.lua   Profiles
Options.lua    Options window
Modules/       One file per feature
media/         Textures
```

## Installation

Copy the repository to `World of Warcraft/_retail_/Interface/AddOns/RaimkUI`, restart the game and open the options with `/rui`.

## More information

[Addon guide](docs/GUIDE.md) · [Changelog](CHANGELOG.md)

## License

© 2026 RaimkEU. All rights reserved. The code is published for viewing only: copying it, redistributing it or publishing modified versions is not allowed without written permission. Full terms in [LICENSE.txt](LICENSE.txt). World of Warcraft and its game artwork are property of Blizzard Entertainment.
