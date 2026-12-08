# AFCD MCP Server

A [Model Context Protocol](https://modelcontextprotocol.io) server that exposes the [Australian Food Composition Database (AFCD)](https://www.foodstandards.gov.au/science-and-research/food-composition-and-safety-research/afcd) as a tool for AI assistants.

Built with Ruby on Rails 7.2, [fast-mcp](https://github.com/yjacket/fast-mcp), and SQLite with FTS5 full-text search.

## Requirements

- Ruby 4.0.10
- SQLite (with FTS5, included in macOS system SQLite)

## Setup

```bash
bundle install
bin/rails db:create db:migrate
bin/rails afcd:import CSV_PATH=db/csv/import.csv
```

## Running

```bash
bin/dev
```

Server starts at `http://localhost:3000`. The MCP endpoint is at `/mcp/sse`.

## Authentication

Set the `MCP_AUTH_TOKEN` environment variable to enable bearer token authentication:

```bash
MCP_AUTH_TOKEN=your-secret-token bin/dev
```

When set, all MCP requests must include the header:

```
Authorization: Bearer your-secret-token
```

If the variable is unset, authentication is disabled.

## Claude Desktop configuration

Add to `~/Library/Application Support/Claude/claude_desktop_config.json`:

```json
{
  "mcpServers": {
    "afcd": {
      "command": "/path/to/node",
      "args": [
        "/path/to/mcp-remote/dist/proxy.js",
        "http://localhost:3000/mcp/sse",
        "--header",
        "Authorization: Bearer your-secret-token"
      ]
    }
  }
}
```

Install `mcp-remote` if needed:

```bash
npm install -g mcp-remote
```

## Tools

Every value is per 100 g of edible portion (liquids too, not per 100 mL) and comes with its unit. `null` means AFCD did not analyse the nutrient for that food; it is not zero.

| Tool | Purpose |
|------|---------|
| `query_afcd_food_database` | Search foods by name |
| `get_afcd_foods` | Get foods by `public_food_key`, e.g. to fetch more nutrients or compare foods |
| `compute_afcd_nutrition` | Scale foods to grams and total them, e.g. for a meal or recipe |
| `list_afcd_nutrients` | Every nutrient column with its label, unit and group |

### Choosing nutrients

`query_afcd_food_database`, `get_afcd_foods` and `compute_afcd_nutrition` take an optional `nutrients` array of column names (`sodium_na`, `vitamin_c`), groups (`minerals`, `vitamins`, `fatty_acids`, …) or `"all"`. The nutrient catalogue is `config/nutrients.yml`; kcal values are computed from the kJ columns.

- Without `nutrients`, the tools return the nutrition-label panel: energy (kJ and kcal), protein, fat, saturated fat, available carbohydrate, sugars, dietary fibre and sodium.
- Nutrients named one by one, and the default panel, are returned with `value: null` when not analysed.
- Groups and `"all"` return analysed values only.
- An unknown name returns an error that lists the groups.

Each nutrient comes back as `{ "value": 0.3, "unit": "g" }`. Units are g, mg, µg, kJ and kcal, plus two that are not amounts per 100 g: fatty acids ending in `_t` (`% of total fatty acids`) and amino acids ending in `_mg_gn` (`mg/g nitrogen`).

### `query_afcd_food_database`

Search the AFCD by food name. The search runs these stages in order and returns the first that finds anything:

| Stage (`match`) | What matches |
|-----------------|--------------|
| `all_words`     | Every word of the query is in the name. Words match as stems and prefixes (`tomatoes` → "Tomato", `chick` → "Chicken", "Chickpea"), and common US/UK names also match the Australian term (`yogurt` → "Yoghurt", `ground beef` → "Beef, mince") |
| `any_word`      | At least one word is in the name (queries of 2+ words only) |
| `fuzzy`         | Every word is close to a word in the name: typos (`brocoli` → "Broccoli") and fragments (`ppl` → "Apple") |
| `none`          | Nothing matched; the response includes a `hint` |

Results are ranked by relevance, with matches in the first part of the name (before the first comma) ranked highest. Synonyms live in `config/food_synonyms.yml`.

| Parameter   | Type     | Required | Description                                          |
|-------------|----------|----------|------------------------------------------------------|
| `query`     | string   | yes      | Food name or words from it, e.g. `apple raw`         |
| `nutrients` | string[] | no       | Nutrients to return (see above)                      |
| `limit`     | integer  | no       | Max results, 1–50 (default: 10)                      |
| `verbose`   | boolean  | no       | Deprecated: same as `nutrients: ["all"]`             |

```json
{
  "dataset": "AFCD Release 3 (Food Standards Australia New Zealand)",
  "basis": "per 100 g edible portion",
  "match": "all_words",
  "total_matches": 18,
  "returned": 10,
  "results": [
    {
      "public_food_key": "F000091",
      "food_name": "Apple, fuji, unpeeled, raw",
      "classification": "16101",
      "derivation": "Analysed",
      "nutrients": {
        "energy_with_dietary_fibre_equated": { "value": 245, "unit": "kJ" },
        "energy_with_dietary_fibre_equated_kcal": { "value": 58.6, "unit": "kcal" },
        "protein": { "value": 0.3, "unit": "g" },
        "total_saturated_fatty_acids_equated_g": { "value": null, "unit": "g" }
      }
    }
  ]
}
```

`total_matches` counts every match before `limit` is applied, so `total_matches > returned` means results were cut off.

### `get_afcd_foods`

| Parameter          | Type     | Required | Description                          |
|--------------------|----------|----------|--------------------------------------|
| `public_food_keys` | string[] | yes      | 1–50 keys, e.g. `["F000091"]`        |
| `nutrients`        | string[] | no       | Nutrients to return                  |

Returns `results` in the order of the keys given, and `not_found` for keys that don't exist.

### `compute_afcd_nutrition`

| Parameter   | Type     | Required | Description                                                       |
|-------------|----------|----------|-------------------------------------------------------------------|
| `items`     | object[] | yes      | 1–50 of `{ "public_food_key": "F000091", "grams": 150 }`          |
| `nutrients` | string[] | no       | Nutrients to compute                                              |

Returns each item scaled to its grams and `totals` per nutrient:

```json
"totals": {
  "protein": { "value": 23.35, "unit": "g", "complete": true },
  "vitamin_c": { "value": 7.5, "unit": "mg", "complete": false, "missing_for": ["F000666"] }
}
```

A total with `complete: false` is a lower bound: AFCD has no value for the foods in `missing_for`. Nutrients that are not amounts can't be scaled or added: naming one is an error, and those in a requested group are left out and listed in `excluded`. Unknown keys are an error.

### `list_afcd_nutrients`

Optional `group` argument. Returns `groups`, `default_panel` and `nutrients` (`column`, `label`, `unit`, `group`, `note`).

## Resources

| URI | Content |
|-----|---------|
| `afcd://nutrients` | The nutrient catalogue as JSON (same as `list_afcd_nutrients`) |
| `afcd://about` | Markdown: the dataset, how to read the values, and how to use the tools |
