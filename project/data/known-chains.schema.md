# known-chains.json schema (version 1)

`known-chains.json` is reviewed curation data. It lists Workshop chains the project knows about, so the
service can suggest profiles. It holds Workshop ids and display names only; never Workshop description text.
The launcher passes it to the service as hints; chain resolution itself happens in the service.

Top level object:

| Key | Type | Meaning |
|---|---|---|
| `schema` | integer | Always `1` for this version of the format. |
| `chains` | array of chain objects | The known chains, in any order. Empty is valid. |

Chain object:

| Key | Type | Meaning |
|---|---|---|
| `key` | string | Stable identifier, lower case letters, digits and `-`. Unique in the file. |
| `name` | string | Display name shown to the player. |
| `layers` | array of strings | Workshop ids, leaf first, each a string of decimal digits. At least one. |

Rules:

- No other keys. Unknown keys are an error for the reviewer, not something the launcher guesses about.
- Every entry is reviewed by a person before it merges.
