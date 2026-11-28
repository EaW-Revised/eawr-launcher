# known-chains.json schema (version 1)

`known-chains.json` is reviewed curation data passed unchanged to `chain.resolve`.
The service owns validation and resolution; the launcher never guesses dependencies.

| Key | Type | Meaning |
|---|---|---|
| `format` | string | Always `eawr-known-chains`. |
| `version` | integer | Always `1`. |
| `chains` | array | Known-chain entries; empty is valid. |

Each entry describes one Workshop item:

| Key | Type | Meaning |
|---|---|---|
| `id` | string | The item's decimal Workshop id. |
| `name` | string | Display name. |
| `parents` | array of strings | Parent Workshop ids, in precedence order. |
| `source` | string | Required. `modinfo`, `owner-profile:<name>` or `workshop-page:<yyyy-mm-dd>`. |
| `evidence` | string | Required. Path or note showing the source (see `known-chains.sources.md`). The service ignores both fields. |
| `role` | optional string | `playable`, `parent-only` or `unknown`. |

Every entry needs a source; nothing is added from memory or from Steam 'Required items'. Every entry is reviewed before merging. Store Workshop ids and display names only, never Workshop
page description text. The service's protocol 1.1 and known-chain parser are authoritative.
