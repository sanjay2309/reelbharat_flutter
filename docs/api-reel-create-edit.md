# Reel Bharat — Create / Edit Reel API (Mobile App Contract)

**Base URL:** `https://api.reelbharat.com/api/v1`  
**Auth:** `Authorization: Bearer <JWT>` (required on all endpoints below)

---

## 1. Create reel (manual upload)

| | |
|---|---|
| **Method** | `POST` |
| **Path** | `/reel/create-reel-manual` |
| **Content-Type** | `multipart/form-data` |

### Form fields

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| `category_id` | string | Yes | Category ID (e.g. `"16"`) |
| `field_json` | string | Yes | **JSON string** — array of dynamic field values (see below) |
| `is_ai` | string | Yes | `"0"` = manual upload, `"1"` = AI-generated reel |
| `video` | file | Yes | Video file (mp4, mov, etc.) |
| `script` | string | No | Only when `is_ai=1` — ElevenLabs alignment / TTS script JSON string |

### `field_json` format

Must be a **string** in multipart (not a nested form object). Value is JSON-encoded array:

```json
[
  { "field_id": 119, "field_value": "ઓનર" },
  { "field_id": 122, "field_value": "૨ BHK ફ્લેટ" },
  { "field_id": 123, "field_value": "ઇસ્કોન ચાર રસ્તા" }
]
```

| Key | Type | Notes |
|-----|------|--------|
| `field_id` | number | From `GET /get-category-fields` (`field_id`) |
| `field_value` | string | User input; dropdown/radio = selected label; checkbox = comma-separated labels |

**App does NOT send** on create: `reel_title`, `description`, `price`, `location`, `state`, `city` — listing data comes only from `field_json`.

### cURL (manual — `is_ai=0`)

```bash
curl --location --request POST 'https://api.reelbharat.com/api/v1/reel/create-reel-manual' \
  --header 'Authorization: Bearer YOUR_JWT_TOKEN' \
  --form 'category_id="16"' \
  --form 'field_json="[{\"field_id\":119,\"field_value\":\"ઓનર\"},{\"field_id\":122,\"field_value\":\"૨ BHK ફ્લેટ\"},{\"field_id\":123,\"field_value\":\"ઇસ્કોન ચાર રસ્તા\"},{\"field_id\":124,\"field_value\":\"૮૭૭૩૪૮૩૭૪૮૭\"},{\"field_id\":138,\"field_value\":\"Ahmedabad\"},{\"field_id\":139,\"field_value\":\"અમદાવાદ\"},{\"field_id\":126,\"field_value\":\"ઇસ્કોન\"},{\"field_id\":120,\"field_value\":\"ફ્લેટ\"},{\"field_id\":125,\"field_value\":\"સેલ\"},{\"field_id\":127,\"field_value\":\"2000\"},{\"field_id\":128,\"field_value\":\"રેડી\"},{\"field_id\":129,\"field_value\":\"લિફ્ટ\"},{\"field_id\":130,\"field_value\":\"hi hi ha ha\"},{\"field_id\":131,\"field_value\":\"testttttttt\"},{\"field_id\":132,\"field_value\":\"877348\"},{\"field_id\":121,\"field_value\":\"ઓફર અથવા પ્રમોશન\"},{\"field_id\":133,\"field_value\":\"સીરિયસ\"},{\"field_id\":134,\"field_value\":\"ડાયરેક્ટ ઓફર\"},{\"field_id\":135,\"field_value\":\"પ્રોફેશનલ\"},{\"field_id\":136,\"field_value\":\"વિઝિટ\"},{\"field_id\":137,\"field_value\":\"અફોર્ડેબલ પ્રાઈસ\"}]"' \
  --form 'is_ai="0"' \
  --form 'video=@"/path/to/video.mp4"'
```

### cURL (AI reel — `is_ai=1`)

Same as above, plus:

```bash
  --form 'is_ai="1"' \
  --form 'script="{\"alignment\":{...}}"'
```

(`script` = optional JSON string from ElevenLabs alignment; exact shape as agreed with backend.)

### Expected success response (example)

```json
{
  "success": true,
  "message": "Reel created successfully",
  "data": { }
}
```

### Local dev

Replace host with: `http://localhost:3001/api/v1`

---

## 2. Edit reel (existing listing)

| | |
|---|---|
| **Method** | `POST` |
| **Path** | `/reel/edit-reel` |
| **Content-Type** | `application/json` |

### JSON body

```json
{
  "reel_id": 69,
  "reel_title": "Listing title",
  "description": "Description text",
  "price": "2000",
  "state": "",
  "city": "",
  "location": "Ahmedabad",
  "field_json": [
    { "field_id": 119, "field_value": "ઓનર" },
    { "field_id": 122, "field_value": "૨ BHK ફ્લેટ" }
  ]
}
```

| Field | Type | Required | Notes |
|-------|------|----------|--------|
| `reel_id` | number | Yes | Reel to update |
| `reel_title` | string | Yes | App derives from dynamic fields when possible |
| `description` | string | Yes | |
| `price` | string | Yes | |
| `state` | string | No | App may send `""` if not used |
| `city` | string | No | App may send `""` if not used |
| `location` | string | Yes | |
| `field_json` | array | Yes | Same objects as create; **native JSON array** (not stringified) |

### cURL

```bash
curl --location --request POST 'https://api.reelbharat.com/api/v1/reel/edit-reel' \
  --header 'Authorization: Bearer YOUR_JWT_TOKEN' \
  --header 'Content-Type: application/json' \
  --data '{
    "reel_id": 69,
    "reel_title": "૨ BHK ફ્લેટ",
    "description": "Details here",
    "price": "2000",
    "state": "",
    "city": "",
    "location": "ઇસ્કોન ચાર રસ્તા",
    "field_json": [
      { "field_id": 119, "field_value": "ઓનર" },
      { "field_id": 122, "field_value": "૨ BHK ફ્લેટ" }
    ]
  }'
```

---

## 3. Related: category fields (for form UI)

| | |
|---|---|
| **Method** | `GET` or `POST` (as per your Postman collection) |
| **Path** | `/get-category-fields` |
| **Params** | `category_id`, `language_id` |

Response must include per field: `field_id`, `field_type`, `field_label`, `field_values`, `group`, `is_required`, `ordering`.

App maps UI values → `field_json` using **`field_id`** + user **`field_value`**.

---

## 4. Create vs Edit — difference summary

| | **Create** (`create-reel-manual`) | **Edit** (`edit-reel`) |
|---|-----------------------------------|-------------------------|
| Body | `multipart/form-data` | `application/json` |
| `field_json` | **String** (JSON encoded once) | **Array** in JSON body |
| Video | Required file `video` | Not in this call |
| Legacy fields | Not sent | `reel_title`, `description`, `price`, `state`, `city`, `location` sent |

---

## 5. Backend checklist

- [ ] Accept `field_json` as multipart **string** on create (parse with `JSON.parse`).
- [ ] Persist all `field_id` / `field_value` pairs for the reel’s category.
- [ ] Return `field_id` in reel detail APIs so edit form can prefill.
- [ ] `is_ai=1` + optional `script` for AI flow; `is_ai=0` for manual upload.

---

*Document generated from Reel Bharat mobile app (`lib/services/api_service.dart`) — May 2026.*
