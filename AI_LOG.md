# AI Log: MythicPSA Integration

**Tools used:** Claude Sonnet 4.5 (architecture, scaffolding, test structure), GitHub Copilot (inline completions in VS Code)

---

## How I used AI in this project

I used Claude as a pairing partner throughout: to think through architecture before writing code, to produce boilerplate I could read and verify, and to generate test scaffolding. Copilot handled repetitive inline completions like migration columns and RSpec `let` chains.

My rule throughout was: AI for structure and patterns, curl for facts. I pasted the OpenAPI spec into Claude for several prompts, which turned out to be a significant source of errors because the spec's key casing is wrong for every single endpoint. All three "AI was wrong" items below trace back to the spec disagreeing with the live API, exactly the scenario the assignment warns about.

---

## Effective prompts

### 1. Designing the upsert / idempotency pattern

**Prompt:**
> I'm building a Rails sync service that runs on a schedule. I have an ActiveRecord model with an `external_id` column that is the upstream identifier. I need a pattern that finds or initializes by external_id, assigns new attributes, and then tells me whether the record was created, updated, or unchanged so I can print a summary. I don't want upsert_all because I need the changed? check. Show me the cleanest Ruby implementation.

**What Claude produced:**
```ruby
def upsert(attrs)
  record = model_class.find_or_initialize_by(external_id: attrs[:external_id])
  record.assign_attributes(attrs)
  if record.new_record?
    record.save!
    @result.created += 1
  elsif record.changed?
    record.save!
    @result.updated += 1
  else
    @result.unchanged += 1
  end
rescue ActiveRecord::RecordInvalid => e
  @result.errors << "#{attrs[:external_id]}: #{e.message}"
end
```

**Why it worked:** The structure was right on the first try. More usefully, Claude proactively warned about a trap I had not considered: `changed?` compares in-memory attributes against what was loaded from the database. If the mapper assigns a raw string like `"2025-07-13T17:52:09Z"` but ActiveRecord stores it as a parsed Time, the comparison returns `true` on every run even when nothing upstream actually changed. Every record then appears "updated" on the second sync and the idempotency demo looks broken. That warning pushed me to normalize types carefully in every mapper, which directly helped me handle the `monthly_cost` string issue described below.

---

### 2. Building the retry / backoff client

**Prompt:**
> Write a Faraday-based API client with exponential backoff and jitter. It should retry on 429 and 5xx, raise immediately on other 4xx errors, and catch Faraday::TimeoutError and Faraday::ConnectionFailed. Cap at 5 attempts. Make the backoff lambda injectable so tests do not sleep. Use begin/rescue/retry rather than Faraday middleware so the logic is explicit.

**What Claude produced (condensed):**
```ruby
def get(path, params = {})
  attempts = 0
  begin
    attempts += 1
    resp = @conn.get(path, params)
    case resp.status
    when 200            then resp.body
    when 429, (500..599) then raise TransientError, "HTTP #{resp.status}"
    else raise Error, "HTTP #{resp.status} on #{path}"
    end
  rescue TransientError, Faraday::TimeoutError, Faraday::ConnectionFailed => e
    raise Error, "gave up after #{attempts} attempts: #{e.message}" if attempts >= MAX_ATTEMPTS
    @backoff.call(attempts)
    retry
  end
end
```

**Why it worked:** The injectable backoff (`backoff: ->(n) { sleep(0.5 * 2**n + rand * 0.3) }`, replaced with `->(n) {}` in tests) meant I never had to stub `Kernel.sleep` globally. Claude also suggested capping jitter at `rand * 0.3` rather than a full random interval so worst-case wait time stays bounded. I used this nearly verbatim after confirming it handled the transient failure spec correctly.

---

### 3. Generating the pagination loop

**Prompt:**
> Here is the OpenAPI spec for the MythicPSA API. Write a Ruby method called `each_record` that takes an API path, fetches pages using cursor pagination, and yields each record. Follow the next cursor until it is nil or empty. Guard against an infinite loop if the API ever returns a repeating cursor.

(I pasted the full OpenAPI YAML into the prompt.)

**What Claude produced:**
```ruby
def each_record(path)
  cursor = nil
  seen_cursors = Set.new
  loop do
    params = { limit: 100 }
    params[:cursor] = cursor if cursor
    body = get(path, params)
    Array(body["Data"]).each { |rec| yield rec }
    cursor = body["NextCursor"]
    break if cursor.nil? || cursor.to_s.strip.empty?
    raise Error, "cursor loop detected at #{cursor}" unless seen_cursors.add?(cursor)
  end
end
```

**Why I flagged it immediately:** Claude read the spec and faithfully used PascalCase keys: `body["Data"]`, `body["NextCursor"]`. The spec declares these as `Data`, `NextCursor`, and `Total`. But the assignment says "where the documentation and the live responses ever differ, trust the live responses," so I curled the endpoints before running any code. This turned out to be the single biggest error in the session. See below.

---

## Where AI was wrong

### 1. The OpenAPI spec is wrong about every key name

This was the most consequential error.

I gave Claude the OpenAPI spec and asked it to generate the pagination loop, connection test, and all four mapper methods. Claude faithfully followed the spec and used PascalCase keys throughout:

```ruby
# Connection test (AI-generated from spec):
response["Status"] == "ok"
response["Account"]["Name"]

# Pagination loop (AI-generated from spec):
Array(body["Data"]).each { |rec| yield rec }
cursor = body["NextCursor"]

# Organization mapper (AI-generated from spec):
{ external_id: rec["Id"], name: rec["Name"], city: rec["City"], state: rec["State"] }
```

Every one of these key references is wrong. The live API returns snake_case across all endpoints:

```
$ curl -s "$BASE/api/v1/me" -H "$KEY"
{"status":"ok","account":{"id":"acct_mythic","name":"Mythic MSP Demo","region":"us"}}

$ curl -s "$BASE/api/v1/organizations" -H "$KEY"
{"data":[{"id":"org_8cc5d5cd1de8871794d3","name":"Ridgeline Dental Group","city":"Austin","state":"TX","active":true,"external_ref":"MYT-1000"},...],"next_cursor":null,"total":8}

$ curl -s "$BASE/api/v1/configurations" -H "$KEY"
{"data":[{"id":"cfg_b65f3946587a97a5b6ff","organization_id":"org_e086d0b19302b823ed38","name":"SERVER-0001","configuration_type":"Server","serial_number":"13F6BDF8D8BC","status":"active","last_seen_at":"2025-07-13T17:52:09Z"},...],"next_cursor":"b2Zmc2V0OjUw","total":250}

$ curl -s "$BASE/api/v1/agreements" -H "$KEY"
{"data":[{"id":"agr_79f003389b5223541cf9","organization_id":"org_8cc5d5cd1de8871794d3","name":"Managed Services Agreement","type":"Managed Services","monthly_cost":"2978","active":true},...],"next_cursor":null,"total":13}
```

The envelope uses `data`, `next_cursor`, `total`. Records use `id`, `name`, `organization_id`, `configuration_type`, `serial_number`, `last_seen_at`, `monthly_cost`. Everything is snake_case. The spec is wrong about every key across every endpoint.

**The failure mode is silent.** `body["Data"]` returns `nil` when the real key is `data`. `Array(nil)` returns `[]`. The pagination loop exits immediately, the sync finishes with zero errors and zero records imported, and the database is empty. No exception, no warning. A developer who trusted the spec and skipped curl would see a clean sync run and assume it worked.

**How I caught it:** Before running any generated code, I curled all five endpoints and saved the raw responses. The mismatch was obvious on the first response.

**What I did:** Replaced all PascalCase key references with the actual snake_case keys from the live responses, and added a defensive envelope check to make the failure loud if the key is ever wrong:

```ruby
def each_record(path)
  cursor = nil
  seen_cursors = Set.new
  loop do
    params = { limit: 100 }
    params[:cursor] = cursor if cursor
    body = get(path, params)

    # fail loudly if the key is wrong; silent nil is worse than a crash
    raise Error, "unexpected response shape (keys: #{body.keys})" unless body.key?("data")

    Array(body["data"]).each { |rec| yield rec }
    cursor = body["next_cursor"]
    break if cursor.nil? || cursor.to_s.strip.empty?
    raise Error, "cursor loop detected at #{cursor}" unless seen_cursors.add?(cursor)
  end
end
```

**Lesson:** AI will faithfully follow whatever documentation you give it. If the docs are wrong, the generated code is wrong. The assignment explicitly warns about this: "treat the live responses as the source of truth." Curl every endpoint before writing any mapper.

---

### 2. API field names do not match local model column names

After fixing the casing issue, there was a second layer of field name errors. The project spec defines the local Device model with a `device_type` column and the Agreement model with an `agreement_type` column. When I asked Claude to write the mappers, it assumed the API field names would match the local column names:

```ruby
# AI-generated Device mapper (wrong field name):
device_type: rec["device_type"]

# AI-generated Agreement mapper (wrong field name):
agreement_type: rec["agreement_type"]
```

The live API uses different names:
- API returns `"configuration_type"` (e.g. `"Server"`, `"Firewall"`, `"NAS"`) but the local model column is `device_type`
- API returns `"type"` (e.g. `"Managed Services"`, `"Backup & DR"`, `"VoIP"`) but the local model column is `agreement_type`

`rec["device_type"]` returns `nil` silently. Every Device would be saved with a null device_type.

**How I caught it:** Comparing the curl output field names against the model schema. The API's `configuration_type` and the model's `device_type` clearly refer to the same data but use different names.

**What I did:** Wrote the mappers as explicit translations between the two naming systems:

```ruby
def map_device(rec)
  {
    external_id: rec["id"].to_s,
    name: rec["name"],
    device_type: rec["configuration_type"],
    serial_number: rec["serial_number"],
    status: rec["status"],
    last_seen_at: parse_time(rec["last_seen_at"]),
    company_id: company_id_for(rec["organization_id"])
  }
end

def map_agreement(rec)
  {
    external_id: rec["id"].to_s,
    name: rec["name"],
    agreement_type: rec["type"],
    monthly_cost: rec["monthly_cost"].presence&.to_d,
    company_id: company_id_for(rec["organization_id"])
  }
end
```

**Lesson:** A mapper's job is to translate between two different schemas. AI only saw the local model and assumed the API matches it 1:1. The field names have to come from reading the API, not from the model.

---

### 3. `monthly_cost` is a string with whole-number values

When I asked Claude to draft the Agreement mapper and migration, it generated the migration correctly (`t.decimal :monthly_cost, precision: 12, scale: 2`) but assumed the API would return a JSON number like `149.99`. The OpenAPI spec confirms `monthly_cost` is `type: string`, and the live responses show whole-number strings with no decimal point:

```json
{"monthly_cost":"2978"}
{"monthly_cost":"1563"}
{"monthly_cost":"772"}
```

The values are strings like `"2978"`, not numbers like `2978` or `2978.00`. This matters in three ways.

First, the `changed?` coercion issue from prompt 1. If the mapper converts `"2978"` to `BigDecimal("2978.0")` and stores it, the next run needs to produce the exact same BigDecimal from the same string. The `.to_d` conversion is stable for this case, but I confirmed it explicitly rather than assuming.

Second, a string-typed cost field signals that the upstream system might store values inconsistently. Future values could arrive as `"2978.50"`, `"2978.5"`, `""`, or `nil`. I added `.presence` to handle blank strings:

```ruby
monthly_cost: rec["monthly_cost"].presence&.to_d
```

Without `.presence`, a blank string would convert to `BigDecimal("0.0")`, which is wrong: zero dollars is a valid cost, but "not set" should be `nil`.

Third, Claude's initial mapper had `rec["MonthlyCost"].to_d` (PascalCase from the spec), which would have hit the casing bug from issue 1 and called `.to_d` on `nil`, raising `NoMethodError`. So the casing error and the type error would have compounded into a crash on the first Agreement.

**How I caught it:** Curling the agreements endpoint and reading the actual values before writing the mapper.

---

## Overall assessment

Claude was most valuable for: idiomatic Ruby patterns, architecture tradeoffs (per-record saves vs. bulk upsert, skip-on-missing-parent vs. abort), the retry/backoff structure, and test scaffolding. It saved roughly 2 hours on boilerplate and proactively warned about the `changed?` coercion trap before I hit it.

It was not reliable for: anything that required knowing what the live API returns. The root cause was the same across all three errors: I gave Claude the OpenAPI spec, and the spec is wrong about every key name (PascalCase in the spec, snake_case in the live API). Claude followed the documentation faithfully, which is exactly what made it wrong. The rule that held throughout: **AI owns the structure, curl owns the field names.**
