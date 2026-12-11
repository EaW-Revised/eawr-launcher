# Inspirations

Design ideas, patterns and file formats adopted from other mod tools, with source and licence.

| Idea / format | Source | Licence | Where used |
|---|---|---|---|
| Profiles, priority-ordered load order, separators, overrides/overridden conflict flags | Mod Organizer 2 (github.com/ModOrganizer2) | GPL-3.0 | load-order and conflict views (design: game repo docs/design/mod-manager.md) |
| Per-record column comparison (base value, each layer, winner) | TES5Edit / xEdit (github.com/TES5Edit/TES5Edit) | MPL-2.0 | record view (planned) |

The main screen uses MO2's modlist/priority UX as its model: explicit per-profile ordering, drag or keyboard/controller
moves, add/remove controls, and display-only separators. This is independently written GDScript; no source files
were copied or ported. The fixed EaW and FoC bases come first and the strongest layer is displayed last with the highest priority number (higher # wins). Dependency
checks are service results, never inferred from the visible rows.

Workshop W1 opens `steam://url/CommunityFilePage/<id>` or `steam://url/SteamWorkshopPage/32470` with
`OS.shell_open`. Steam handles browsing and downloads. Returning to the manager does nothing automatically;
Refresh explicitly reruns paged `mods.discover` and reloads the selected profile. No background polling or
network client is added.

Player order validation uses capability-gated `chain.check` (planned protocol 1.2):
`{layers:[{key}],accepted_warnings:[codes]}` returns `{launchable,rows:[{key,why,state}],warnings:[{code,key,message}]}`.
Warnings are displayed verbatim and acceptance resubmits the same order and service codes for a fresh decision.
With protocol 1.1, the manager displays "Order not checked by this EAWR version" and permits saving player order.
The profile row also says "order not checked". Play requires a separate "Play anyway?" confirmation for each launch
attempt; Cancel sends no save or launch request. It does not substitute `chain.resolve` or invent dependency warnings. Chain-derived profiles still use
`chain.resolve`. The service remains the only profile writer.

Unsaved load-order edits are protected before profile switches, Refresh, New, Copy, Rename and Delete. The player
chooses Save, Discard or Cancel; a rejected save keeps the draft and cancels the pending navigation action. A vetoed
Play never arms a later save, rename, copy or warning acceptance to launch the game.


The two-pane toolbar/list/details layout, collapsible separators and `modlist.txt` interchange adopt
[Mod Organizer 2](https://github.com/ModOrganizer2/modorganizer)'s GPL-3.0 UX and text-format conventions.
`+`, `-` and `*` encode enabled, disabled and unmanaged entries; `_separator` marks group rows.
The implementation is independently written typed GDScript; no MO2 source is copied or ported.
EAWR maps text names to exact stable IDs/folders and rejects unknown or ambiguous imports visibly.
It does not provide MO2's virtual filesystem, per-file hiding, or dependency resolution in scripts.


The synthetic interoperability fixture `project/tests/fixtures/mo2_modlist.txt` follows MO2 commit
[`4ba22f0d8b6f9e08e44008b8395cd774551b4ebe`](https://github.com/ModOrganizer2/modorganizer/tree/4ba22f0d8b6f9e08e44008b8395cd774551b4ebe):
`src/profile.cpp`, `Profile::doWriteModlist` writes a sign plus the full name and CRLF in descending
priority order. `src/modinfo.cpp`, `ModInfo::isSeparatorName` identifies names ending `_separator`;
`src/modinfoseparator.h`, `ModInfoSeparator::canBeEnabled` returns false, giving the ordinary disabled
separator form `-Campaign_separator`. The launcher also accepts an enabled separator line when a file
contains one; an exact known layer identity takes precedence over the suffix convention. This is
format verification against GPL-3.0-or-later source, not a source-code port.


Our independent GDScript implementation and synthetic fixtures are GPL-3.0-or-later under the launcher's
LICENSE; the upstream project labels in the table describe those projects' licences.
