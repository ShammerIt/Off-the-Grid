# Off the Grid 1.1.1 native plugin source

Players can use the [full 1.1.1 release](https://github.com/ShammerIt/Off-the-Grid/releases/tag/v1.1.1). This directory is for reviewing or rebuilding the three Windows x64 plugins in [plugins](../plugins/).

| Release file | Source | Purpose |
| --- | --- | --- |
| `off_the_grid_native_wardrobe.asi` | [bridge.cpp](bridge.cpp), [native_wardrobe.cpp](native_wardrobe.cpp), [adapter.h](adapter.h) | Opens the game wardrobe from a camper |
| `off_the_grid_pantry.asi` | [pantry.cpp](pantry.cpp), [consumables.hpp](consumables.hpp) | Handles food and drink requests from the fridge and cooler |
| `off_the_grid_tent.asi` | [tent.cpp](tent.cpp), [counter.h](counter.h), [display.h](display.h), [region.h](region.h), [slot.h](slot.h), [visible.h](visible.h) | Displays the tent in the equipment wheel |

## Build on Windows

1. Install Visual Studio 2022 Build Tools with the MSVC v143 x64 tools and a Windows SDK.
2. Open an **x64 Native Tools Command Prompt for VS 2022** and change to this directory.
3. Run [build.cmd](build.cmd). It generates the ViceHook import library from [ViceHook.def](sdk/ViceHook.def), compiles all three plugins and runs the pantry and tent tests. The optional [checkslot.cpp](checkslot.cpp) utility uses [replay.h](replay.h) and requires separate input. The build compiles that utility without running it.
4. Find the three release-named files in `native\build\plugins`. The build leaves the game and the checked-in plugins untouched.

The wardrobe and pantry plugins retain their original Rolling Home linker names and internal identifiers for compatibility. The build copies them to the Off the Grid filenames used in the release. Install only one copy of each plugin.

The native integration targets game build 1.0.2.1. The game, VISE and ViceHook runtimes are separate. For this release, rebuilding with MSVC 14.44.35207 produced files matching the distributed binaries apart from the PE header and debug directory timestamps. Other toolchains can produce different binaries.

## Credits and licensing

The repository's [MIT grant](../LICENSING.md) covers ShammerIt's original Luau code only. Publication of the native source for review does not extend that grant to original C++ code or compiled plugins. Third-party components retain their own terms.

- The wardrobe implementation adapts `src/native_wardrobe.cpp` from [Kerosene](https://github.com/ACDevkit/Kerosene). The pantry includes a food-only subset of its `src/wallet.cpp`. The ViceHook export definition also comes from the Kerosene SDK bundle. See [Kerosene's MIT notice](LICENSE-Kerosene.txt).
- The [ViceHook](https://github.com/0x000NULL/vicehook) SDK headers are included with the [ViceHook MIT notice](LICENSE-ViceHook.txt). The [VISE](https://github.com/letilav0/VISE) plugin interface is included with the [VISE MIT notice](LICENSE-VISE.txt).
- [natives.h](sdk/natives.h) contains C++ wrappers generated for ViceHook from the GTA VI NativeDB provided by [ScriptHook VI](https://github.com/modpapi/scripthook-vi). The underlying data is licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The header preserves the attribution and description of changes.
