# Third-party notices

This launcher is licensed under GPL-3.0-or-later (see `LICENSE`).

Every file or substantial snippet reused from another project is listed here with its source repository, path,
licence and commit. Files taken from MPL-2.0 projects keep their original licence header and stay under MPL-2.0.

| Launcher file | Source project | Source path | Licence | Source commit |
|---|---|---|---|---|
| (none yet) | | | | |

Design ideas and file formats adopted from other tools (without copied code) are described in
`docs/design/inspirations.md`.


MO2 UX and file-format reuse (no copied source): `project/src/manager/modlist_format.gd`,
`load_order_editor.gd`, `load_order_tree.gd`, `order_list_tools.gd` and `project/scenes/manager.tscn`
adopt the two-pane layout, priority numbering, separators and `modlist.txt` conventions from
[Mod Organizer 2](https://github.com/ModOrganizer2/modorganizer), GPL-3.0.
This is design/format compatibility implemented independently in GDScript, rather than a source-file port;
there is no upstream source-file commit to attribute. See `docs/design/inspirations.md`.


The synthetic `project/tests/fixtures/mo2_modlist.txt` format was verified against
ModOrganizer2/modorganizer commit `4ba22f0d8b6f9e08e44008b8395cd774551b4ebe`,
`src/profile.cpp` (`Profile::doWriteModlist`), `src/modinfo.cpp` (`ModInfo::isSeparatorName`),
and `src/modinfoseparator.h` (`ModInfoSeparator::canBeEnabled`), GPL-3.0-or-later.
No upstream implementation is copied into the fixture or codec.


The independently written launcher implementations and synthetic tests described above are licensed under
GPL-3.0-or-later, as is the rest of this launcher. Upstream project licence labels identify their own terms.
