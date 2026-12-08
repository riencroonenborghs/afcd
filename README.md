# AFCD MCP Server

A [Model Context Protocol](https://modelcontextprotocol.io) server that exposes the [Australian Food Composition Database (AFCD)](https://www.foodstandards.gov.au/science-and-research/food-composition-and-safety-research/afcd) as a tool for AI assistants.

Built with Ruby on Rails 7.2, [fast-mcp](https://github.com/yjacket/fast-mcp), and SQLite with FTS5 full-text search.

## Requirements

- Ruby 3.3.9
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

## Available tool

### `query_afcd_food_database`

Search the AFCD by food name. The search runs these stages in order and returns the first that finds anything:

| Stage (`match`) | What matches |
|-----------------|--------------|
| `all_words`     | Every word of the query is in the name. Words match as stems and prefixes (`tomatoes` → "Tomato", `chick` → "Chicken", "Chickpea"), and common US/UK names also match the Australian term (`yogurt` → "Yoghurt", `ground beef` → "Beef, mince") |
| `any_word`      | At least one word is in the name (queries of 2+ words only) |
| `fuzzy`         | Every word is close to a word in the name: typos (`brocoli` → "Broccoli") and fragments (`ppl` → "Apple") |
| `none`          | Nothing matched; the response includes a `hint` |

Results are ranked by relevance, with matches in the first part of the name (before the first comma) ranked highest. Synonyms live in `config/food_synonyms.yml`.

| Parameter | Type    | Required | Description                                      |
|-----------|---------|----------|--------------------------------------------------|
| `query`   | string  | yes      | Food name or words from it, e.g. `apple raw`     |
| `verbose` | boolean | no       | Return all nutrient fields (default: false)      |
| `limit`   | integer | no       | Max results, 1–50 (default: 10)                  |

Response:

```json
{
  "match": "all_words",
  "total_matches": 18,
  "returned": 10,
  "results": [ { "public_food_key": "F000091", "food_name": "Apple, fuji, unpeeled, raw", ... } ]
}
```

`total_matches` counts every match before `limit` is applied, so `total_matches > returned` means results were cut off.

Default (non-verbose) response fields: `public_food_key`, `food_name`, `classification`, `energy_with_dietary_fibre_equated` (kJ), `energy_with_dietary_fibre_equated_kcal`, `protein`, `fat_total`, `available_carbohydrate_without_sugar_alcohols`, `total_dietary_fibre`.

Verbose mode adds all ~200 nutrient fields including minerals, vitamins, fatty acids, and amino acids, plus kcal conversions for both energy fields.
