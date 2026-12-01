# Solar Lens - Custom Image Upload Server

Azure Functions-based image upload service for Solar Lens tvOS app. Allows users to upload custom logos and backgrounds by scanning a QR code.

## Architecture

```
┌─────────────────┐         ┌──────────────────┐         ┌─────────────────┐
│  tvOS App       │◄────────┤  Azure Functions ├────────►│  Azure Blob     │
│  (Receiver)     │         │  + Static Web    │         │  Storage        │
└─────────────────┘         └──────────────────┘         └─────────────────┘
        │                            │
        │                            │
        └────────────────────────────┘
              QR Code Scanning
```

**Flow:**
1. tvOS generates unique device ID → shows QR code
2. User scans QR code → opens web upload page
3. User selects and uploads image → Azure Functions stores in Blob Storage
4. tvOS polls Azure Functions → downloads image
5. Azure Functions deletes image after successful download
6. tvOS saves image locally

## Prerequisites

- [.NET 10 SDK](https://dotnet.microsoft.com/download)
- [Azure CLI](https://docs.microsoft.com/en-us/cli/azure/install-azure-cli)
- [Azure Functions Core Tools v4](https://docs.microsoft.com/en-us/azure/azure-functions/functions-run-local)
- Azure Subscription (free tier works)
- [Azurite](https://docs.microsoft.com/en-us/azure/storage/common/storage-use-azurite) for local development (optional)

## Local Development Setup

### 1. Install Azure Storage Emulator (Azurite)

```bash
npm install -g azurite
```

### 2. Start Azurite

```bash
azurite --silent --location ./azurite --debug ./azurite/debug.log
```

Or use Docker:

```bash
docker run -p 10000:10000 -p 10001:10001 -p 10002:10002 mcr.microsoft.com/azure-storage/azurite
```

### 3. Restore Dependencies

```bash
cd "Solar Lens Server/src/ImageUpload.Functions"
dotnet restore
```

### 4. Run Functions Locally

```bash
cd "Solar Lens Server/src/ImageUpload.Functions"
func start
```

The Functions will be available at `http://localhost:7071/api`

### 5. Serve Web App Locally

For local testing, use any static web server:

```bash
cd "Solar Lens Server/web"
python3 -m http.server 8000
```

Or use npm:

```bash
npx http-server -p 8000
```

The web app will be available at `http://localhost:8000`

### 6. Test Locally

1. Open web app: `http://localhost:8000?device=12345678-1234-1234-1234-123456789abc`
2. Upload an image
3. Check blob storage using Azure Storage Explorer or Azurite

## Azure Deployment

### Step 1: Login to Azure

```bash
az login
az account set --subscription "YOUR_SUBSCRIPTION_NAME_OR_ID"
```

### Step 2: Create Resource Group

```bash
az group create \
  --name rg-solarlens-upload \
  --location westeurope
```

You can use a different location. Check available locations:
```bash
az account list-locations -o table
```

### Step 3: Create Storage Account

```bash
az storage account create \
  --name stsolarlensupload \
  --resource-group rg-solarlens-upload \
  --location westeurope \
  --sku Standard_LRS \
  --kind StorageV2 \
  --access-tier Hot
```

**Note:** Storage account names must be globally unique, lowercase, 3-24 characters. If `stsolarlensupload` is taken, try `stsolarlens[yourname]` or `stsolarlens[random]`.

### Step 4: Create Blob Container

```bash
az storage container create \
  --name uploaded-images \
  --account-name stsolarlensupload \
  --auth-mode login \
  --public-access off
```

### Step 5: Create Function App

```bash
az functionapp create \
  --name solarlens-upload-func \
  --resource-group rg-solarlens-upload \
  --storage-account stsolarlensupload \
  --consumption-plan-location westeurope \
  --runtime dotnet-isolated \
  --runtime-version 10 \
  --functions-version 4 \
  --os-type Linux
```

**Note:** Function app names must be globally unique. If taken, try `solarlens-upload-[yourname]` or `solarlens-upload-[random]`.

### Step 6: Configure Function App Settings

Get the storage connection string:

```bash
STORAGE_CONNECTION=$(az storage account show-connection-string \
  --name stsolarlensupload \
  --resource-group rg-solarlens-upload \
  --output tsv)
```

Configure Function App:

```bash
az functionapp config appsettings set \
  --name solarlens-upload-func \
  --resource-group rg-solarlens-upload \
  --settings \
    "BlobStorageConnectionString=$STORAGE_CONNECTION" \
    "BlobContainerName=uploaded-images" \
    "MaxFileSizeBytes=5242880" \
    "AllowedOrigins=*" \
    "RateLimitRequestsPerMinute=10"
```

### Step 7: Enable CORS

```bash
az functionapp cors add \
  --name solarlens-upload-func \
  --resource-group rg-solarlens-upload \
  --allowed-origins "*"
```

For production, replace `*` with your Static Web App URL.

### Step 8: Deploy Functions

From the project directory:

```bash
cd "Solar Lens Server/src/ImageUpload.Functions"
func azure functionapp publish solarlens-upload-func
```

Or using dotnet:

```bash
dotnet publish --configuration Release --output ./publish
cd publish
zip -r ../deploy.zip .
cd ..
az functionapp deployment source config-zip \
  --name solarlens-upload-func \
  --resource-group rg-solarlens-upload \
  --src deploy.zip
```

### Step 9: Create Static Web App

#### Option A: Using Azure Portal

1. Go to [Azure Portal](https://portal.azure.com)
2. Create new **Static Web App** resource
3. Resource Group: `rg-solarlens-upload`
4. Name: `solarlens-upload-web`
5. Region: West Europe
6. Deployment: Manual
7. Note the auto-generated URL

#### Option B: Using Azure CLI

```bash
az staticwebapp create \
  --name solarlens-upload-web \
  --resource-group rg-solarlens-upload \
  --location westeurope \
  --sku Free
```

### Step 10: Deploy Web App

Get deployment token:

```bash
DEPLOY_TOKEN=$(az staticwebapp secrets list \
  --name solarlens-upload-web \
  --resource-group rg-solarlens-upload \
  --query properties.apiKey -o tsv)
```

Deploy using Static Web Apps CLI:

```bash
cd "Solar Lens Server/web"

# Update API_BASE_URL in app.js first!
# Replace YOUR-FUNCTION-APP with your actual function app name

npm install -g @azure/static-web-apps-cli

swa deploy \
  --deployment-token "$DEPLOY_TOKEN" \
  --app-location . \
  --output-location .
```

### Step 11: Get URLs

Get your Function App URL:

```bash
echo "Function App URL: https://$(az functionapp show \
  --name solarlens-upload-func \
  --resource-group rg-solarlens-upload \
  --query defaultHostName -o tsv)"
```

Get your Static Web App URL:

```bash
az staticwebapp show \
  --name solarlens-upload-web \
  --resource-group rg-solarlens-upload \
  --query defaultHostname -o tsv
```

### Step 12: Update Configuration

#### Update Web App (`web/app.js`)

Replace the API_BASE_URL:

```javascript
API_BASE_URL: window.location.hostname === 'localhost' || window.location.hostname === '127.0.0.1'
    ? 'http://localhost:7071/api'
    : 'https://YOUR-FUNCTION-APP.azurewebsites.net/api',  // UPDATE THIS
```

#### Update tvOS App (`Solar Lens BigScreen/Services/ImageUploadClient.swift`)

Update the production URL:

```swift
#if DEBUG
static let baseURL = "http://localhost:7071/api"
static let webAppURL = "http://localhost:8000"
#else
static let baseURL = "https://YOUR-FUNCTION-APP.azurewebsites.net/api"  // UPDATE THIS
static let webAppURL = "https://YOUR-STATIC-WEB-APP.azurestaticapps.net"  // UPDATE THIS
#endif
```

Redeploy web app after updating the URL.

## Testing Deployment

### Test Upload Endpoint

```bash
DEVICE_ID=$(uuidgen)
echo "Device ID: $DEVICE_ID"

# Create a small test image (1x1 red pixel PNG in base64)
TEST_IMAGE="iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg=="

# Upload
curl -X POST https://YOUR-FUNCTION-APP.azurewebsites.net/api/upload \
  -H "Content-Type: application/json" \
  -d "{\"deviceId\":\"$DEVICE_ID\",\"imageType\":\"logo\",\"imageData\":\"$TEST_IMAGE\",\"format\":\"png\"}"
```

### Test Check Endpoint

```bash
curl https://YOUR-FUNCTION-APP.azurewebsites.net/api/check/$DEVICE_ID
```

Expected response:
```json
{"available":true,"imageType":"logo","format":"png"}
```

### Test Download Endpoint

```bash
curl https://YOUR-FUNCTION-APP.azurewebsites.net/api/download/$DEVICE_ID \
  --output test-download.png
```

### Test Web App

Open: `https://YOUR-STATIC-WEB-APP.azurestaticapps.net?device=12345678-1234-1234-1234-123456789abc`

## Security Considerations

### 1. Rate Limiting

The service implements rate limiting:
- Default: 10 requests per minute per IP
- Configurable via `RateLimitRequestsPerMinute` app setting

To adjust:

```bash
az functionapp config appsettings set \
  --name solarlens-upload-func \
  --resource-group rg-solarlens-upload \
  --settings "RateLimitRequestsPerMinute=20"
```

### 2. File Size Limits

- Default: 5MB max
- Configurable via `MaxFileSizeBytes` app setting

### 3. CORS Configuration

For production, restrict CORS to your Static Web App only:

```bash
az functionapp cors remove \
  --name solarlens-upload-func \
  --resource-group rg-solarlens-upload \
  --allowed-origins "*"

az functionapp cors add \
  --name solarlens-upload-func \
  --resource-group rg-solarlens-upload \
  --allowed-origins "https://YOUR-STATIC-WEB-APP.azurestaticapps.net"
```

### 4. Automatic Cleanup

Add a timer-triggered function to clean up old images:

Create `Functions/CleanupFunction.cs`:

```csharp
[Function("Cleanup")]
public async Task Run([TimerTrigger("0 0 */6 * * *")] TimerInfo timer)
{
    // Runs every 6 hours
    await _blobStorage.CleanupExpiredImagesAsync(TimeSpan.FromHours(24));
}
```

### 5. Budget Alerts

Set up budget alerts to prevent unexpected costs:

```bash
az consumption budget create \
  --resource-group rg-solarlens-upload \
  --budget-name solarlens-monthly-budget \
  --amount 5 \
  --time-grain Monthly \
  --start-date "2024-01-01" \
  --end-date "2025-12-31"
```

### 6. Device ID Validation

The service validates that device IDs are valid UUIDs to prevent injection attacks.

### 7. Content Type Validation

Only PNG and JPEG images are accepted. The service validates:
- File MIME type
- File extension
- Base64 encoding

## Infrastructure baseline

There is no infrastructure-as-code. Everything below was created by hand and
lives only in Azure — the deploy workflow runs `func azure functionapp publish`
and touches code only, so it neither applies nor resets any of it. This table
is the record. If the app ever has to be rebuilt, rebuild it to these values.

| Resource | Value | |
|---|---|---|
| Resource group | `solarlens_prod` | not `rg-solarlens-upload`, which the steps above still name |
| Function app | `solarlens-upload-func` | West Europe, Linux, dotnet-isolated 10, Functions v4 |
| Hosting plan | **Flex Consumption** | not the Consumption plan the create step above produces |
| Instance memory | **512 MB** | see below — the default of 2048 costs four times as much |
| Maximum instances | 100 | |
| Always ready | none | always-ready instances have no free grant at all |
| Storage account | `stsolarlensupload` | Standard LRS; holds the `WakeSchedules` table and the APNs queue |
| App Insights | `solarlens-upload-func` | **workspace-based**, writing into `DefaultWorkspace-<sub>-WEU` in `DefaultResourceGroup-WEU`, 90-day retention |
| Alerts | `solarlens-alerts`, Failure Anomalies | ~CHF 0.12/month, the only fixed cost worth naming |

Two of those bite if you forget them.

**App Insights is not in `solarlens_prod`.** It ingests into the subscription's
default West Europe Log Analytics workspace, which sits in another resource
group. A cost query scoped to `solarlens_prod` therefore reports no ingestion
cost at all, however much is being ingested. Scope to the subscription, or
query the workspace directly.

**The instance memory is the whole cost story.** Flex Consumption offers three
sizes and nothing between them:

| Instance memory | CPU cores | GB-s per billed second |
|---|---|---|
| **512 MB** | 0.25 | 0.5 |
| 2,048 MB (default) | 1 | 2 |
| 4,096 MB | 2 | 4 |

This app does almost nothing per invocation — one HTTP/2 request to APNs and a
table row — so it runs on the smallest. Measured after the change: the working
set settled at ~425 MB, down from ~497 MB on 2,048 MB, because the .NET GC
sizes its heap against the container limit rather than against actual need. The
platform also grants each instance 272 MB on top of the configured size for
host processes, unbilled, so the real ceiling is higher than the number
suggests.

To reapply after a rebuild:

```bash
az functionapp scale config set \
  --resource-group solarlens_prod --name solarlens-upload-func \
  --instance-memory 512 --maximum-instance-count 100
```

Watch `MemoryWorkingSet` for a few hours after any change to this. If it
approaches the limit, or `OutOfMemory` appears in exceptions, go back to 2048 —
correctness first, the difference is a few francs a month.

## Cost Estimation

### Free Tier Limits

**Azure Functions (Flex Consumption):**
- First 250,000 executions per month: free, then $0.40 per million
- First 100,000 GB-s per month: free, then $0.026 per 1,000 GB-s
- Minimum billable execution is **1,000 ms**, rounded up to 100 ms after that —
  a 600 ms push still bills a full second, which is what makes the instance
  memory size the dominant lever

**Azure Blob Storage:**
- First 5GB: ~$0.10/month
- Operations: $0.0004 per 10,000 operations

**Azure Static Web Apps:**
- Free tier: 100GB bandwidth/month
- No cost for hosting

### Measured cost, and what it becomes at scale

Measured over 30 days with two devices on the push pipeline: **CHF 0.49** for
the whole `solarlens_prod` group, of which roughly a quarter is the alert rules
and most of the rest is the queue trigger polling storage. Functions billed
nothing — well inside the free grants. Ingestion billed nothing either, but see
the note above about where it is actually charged.

Projected from that, at 96 silent pushes and ~4 registrations per device per
day:

| | 512 MB | 2,048 MB |
|---|---|---|
| 100 devices | ~CHF 1.70/month | ~CHF 11.60/month |
| 250 devices | ~CHF 8/month | ~CHF 35/month |

The gap is entirely GB-seconds. Executions themselves stay near free — 100
devices generate about 315,000 a month against a 250,000 grant, so a few
rappen. Storage operations scale with pushes but are rounded to nothing at
$0.00036 per 10,000.

App Insights ingestion is the other thing to watch: about 2 GB a month at 100
devices against a 5 GB free grant, in a workspace shared with everything else
in the subscription.

### Cost Optimization Tips

1. **Enable automatic cleanup** to delete old images
2. **Use Standard_LRS storage** (locally redundant, cheapest)
3. **Monitor function execution** times - keep them fast
4. **Set budget alerts** as shown above

## Monitoring

### View Function Logs

```bash
az monitor app-insights component show \
  --app solarlens-upload-func \
  --resource-group rg-solarlens-upload
```

Or view in Azure Portal:
1. Go to Function App
2. Click "Application Insights"
3. View logs, metrics, and failures

### Monitor Storage Usage

```bash
az storage account show-usage \
  --account-name stsolarlensupload \
  --resource-group rg-solarlens-upload
```

### Check Function Status

```bash
az functionapp show \
  --name solarlens-upload-func \
  --resource-group rg-solarlens-upload \
  --query state
```

## Troubleshooting

### Issue: Function returns 500 error

**Check logs:**

```bash
func azure functionapp logstream solarlens-upload-func
```

**Common causes:**
- Missing app settings (BlobStorageConnectionString)
- Blob container doesn't exist
- Storage account connection string incorrect

### Issue: CORS error in web app

**Solution:** Add your Static Web App URL to CORS:

```bash
az functionapp cors add \
  --name solarlens-upload-func \
  --resource-group rg-solarlens-upload \
  --allowed-origins "https://YOUR-STATIC-WEB-APP.azurestaticapps.net"
```

### Issue: Rate limiting too strict

**Increase limit:**

```bash
az functionapp config appsettings set \
  --name solarlens-upload-func \
  --resource-group rg-solarlens-upload \
  --settings "RateLimitRequestsPerMinute=20"
```

### Issue: Deployment fails

**Check .NET version:**

```bash
dotnet --version  # Should be 10.x
```

**Rebuild and retry:**

```bash
dotnet clean
dotnet build --configuration Release
func azure functionapp publish solarlens-upload-func
```

## Cleanup (Delete All Resources)

To delete all Azure resources:

```bash
az group delete \
  --name rg-solarlens-upload \
  --yes \
  --no-wait
```

## Wake Scheduler (push notifications for automations)

Second service in this Function App, added by
[story #9](../specs/stories/009-remote-push-for-automations-and-notifications.md)
and [ADR-006](../specs/adrs/006-server-as-push-alarm-clock.md). It is a **dumb
alarm clock**: devices register *when* they want to be woken, and at that moment
the server sends an APNs push. It never learns what an automation does, never
sees Solar Manager credentials, and never calls the Solar Manager API.

```
iOS app ──PUT/DELETE /api/wake──▶ [WakeUpsert/WakeDelete] ──▶ Table "WakeSchedules"
                                             │                        ▲
                        queued with visibilityTimeout                 │ still wanted?
                        = fireAt − now  (the queue IS the schedule)   │ still this time?
                                             ▼                        │
                                   Queue "apns-push" ──▶ [ApnsSender] ┘
                                                              │
                                                              ├─HTTP/2──▶ APNs
                                                              └─ window? queue the next one
```

**There is no polling timer.** The message is invisible until the push is due,
so it surfaces at the second rather than at the next minute boundary. Windows
keep themselves going by queueing their next occurrence after each send.

Azure Storage caps invisibility at seven days, so a wake-up further out is
queued in hops: the message surfaces after six days, the sender sees the row is
not due yet, and re-queues for the remainder.

Dropping the once-a-minute function also removed the host's per-minute
singleton-lease traffic, which produced roughly 1,300 benign
`409 container already exists` warnings a day and a large share of the
Application Insights ingest.

A once-a-day `DailyHousekeeping` function deletes unfetched images and any wake
row that outlived its window.

### Stored per schedule

Device token, environment (sandbox/production), kind (deadline/window), push
kind (alert/silent), next fire time, cadence + end for windows, the notification
category/deep link/fallback text the **device** supplied (already localized on
the device), and a SHA-256 hash of the install secret. Nothing else.

Rows are deleted as soon as they have served their purpose: a deadline after
its push is accepted, a window when it passes `until`.

### API

| Method | Route | Purpose |
|---|---|---|
| `PUT` | `/api/wake/{scheduleId}` | Create or update a schedule |
| `DELETE` | `/api/wake/{scheduleId}` | Cancel one schedule |
| `DELETE` | `/api/wake` | Forget this device (Settings toggle, logout) |
| `GET` | `/api/wake` | Re-sync / debugging |

**The device token goes in the `X-Device-Token` header, never in the URL.** It
used to be a path segment, which put a full APNs token into every request URL —
and request telemetry is deliberately excluded from App Insights sampling, so
every one of them was retained. Headers are not recorded.

Anonymous like the upload API, rate limited per IP, and additionally guarded by
a per-install secret (`X-Install-Secret` header) that the app generates once and
keeps in its Keychain — otherwise knowing a device token would be enough to
cancel or spam someone else's schedules. The secret is bound to the *device*:
once a token has any row, every further write must present the same secret, so a
leaked token cannot be used to add a schedule with attacker-chosen text. The
query-string form of the secret was removed for the same reason the token moved
out of the path.

> **Breaking change.** App builds up to 4.5.0 (359) call the old routes and will
> get a 404. They fall back to on-device timing exactly as they do when the
> server is unreachable — degraded timing, never wrong behaviour.

Example:

```bash
curl -X PUT "https://<app>.azurewebsites.net/api/wake/$SCHEDULE_ID" \
  -H "X-Device-Token: $TOKEN" \
  -H 'Content-Type: application/json' \
  -d '{
    "environment": "sandbox",
    "kind": "deadline",
    "pushKind": "alert",
    "fireAt": "2026-08-29T17:30:00Z",
    "automation": "AutoResetChargingMode",
    "defaultTitle": "Auto-reset Charging Mode",
    "defaultBody": "Reset time reached — applying charging mode…",
    "installSecret": "<per-install secret>"
  }'
```

Server-side clamping: silent-push windows are forced to a cadence of at least
10 minutes and expire after at most 7 days (the app renews them while a run is
active), and a deadline more than 15 minutes in the past is rejected.

### Monitoring volume and cost

There are no custom App Insights metrics — adding the SDK would mean touching a
package graph this project has already been bitten by (see the pin note in the
`.csproj`). Two structured log lines carry the numbers instead, and the queries
below turn them into the volume behind the bill.

**How many devices use the feature, and what it will cost.** `DailyHousekeeping`
writes one `wake_usage` line a day at `Warning`, which is the level that
function is filtered to, so it always survives:

```kusto
traces
| where message startswith "wake_usage"
| parse message with * "devices=" devices:int " windows=" windows:int
    " deadlines=" deadlines:int " cadence=" cadence:int
    " projected_pushes_per_day=" projected:int
| project timestamp, devices, windows, deadlines, projected
| order by timestamp desc
```

`versions` counts devices per app version, commonest first, e.g.
`4.5.3 (369)=8;4.5.1 (367)=2;unknown=1`. Clients send it as an `X-App-Version`
header on every wake call and the row keeps the last one seen; `unknown` is a
device that last registered from a build predating the header.

That field exists because of a question this server could not answer. When the
aborted-registration share stayed flat after a client fix shipped, there was no
way to tell whether the fix had failed or simply had not reached anyone — the
server knew device tokens and nothing else. A fix that does not work and a fix
nobody installed look identical from here without it.

Note what it cannot do. A `499` means the client hung up before the body
arrived, and binding `HttpRequestData` fails before any of our code runs, so an
aborted request logs no version. The distribution above still answers the
question indirectly: if nine in ten devices report the new version and the abort
rate has not moved, the fix is the problem.

```kusto
traces
| where message startswith "wake_usage"
| parse message with * "versions=" versions:string
| project timestamp, versions
| order by timestamp desc
```

`projected` is `windows × (1440 / cadence)` — the silent pushes a day, which is
the linear cost driver because the sender runs one queue execution per push.
Multiply by 30 for the month and compare against Flex Consumption's **250,000
free executions**: at the default 15-minute cadence that is 96 pushes per device
per day, so the free grant covers roughly **85 devices** with a window open
around the clock. Past that it is $0.40 per million, i.e. cents.

**What actually went out.** `ApnsSender` writes one `wake_push` line per
outcome:

```kusto
traces
| where message startswith "wake_push"
| parse message with * "result=" result:string " push=" push:string " " *
| summarize Pushes = sum(itemCount) by bin(timestamp, 1d), result, push
| order by timestamp desc
```

`sum(itemCount)` rather than `count()` because traces are sampled and each
retained item carries the weight of the ones it stands for. `result` is
`delivered` or `dropped`; a rising `dropped` count is APNs trouble that outlived
the ten-minute retry budget.

The Functions host also emits `ApnsSender Count` as a pre-aggregated custom
metric. It is not sampled and needs no parsing, so it is the better source for a
plain total — but it has no dimensions, which is why the lines above exist.

**Why `Azure.Core` is filtered to `Warning` in `host.json`.** The queue trigger
polls storage every `maxPollingInterval` whether or not a push is due, and the
Azure SDK logs each poll's request and response at `Information`. Measured in
production: 2340 `Azure.Core` records an hour, flat, against four actual pushes
an hour — 95% of the whole workspace's ingestion, and constant no matter how
many devices are registered. That was 3.3 GB a month of the 5 GB free grant
spent watching an idle queue, against 0.006 GB a week for our own function logs.
Filtering the category costs nothing: the five-second interval stays, only its
narration goes.

Note the shape of that setting. Every key under `logLevel` is a log *category*
and every value must be a valid level, so a `_comment` key there is not ignored
— the host rejects it with `Configuration value '…' is not supported` and fails
to start. Comments belong in objects that tolerate unknown keys, such as
`samplingSettings`, or here.

**And why ApnsSender logs one line per push, not eight.** `IHttpClientFactory`
narrates every outbound request in four lines at `Information`, and the Functions
host adds its own `Executing`/`Executed` pair, so a single push wrote eight trace
records of which one was ours. Worse, the SDK's `Sending HTTP request` line
carries the request URI — and an APNs URI ends in the device token, undoing the
redaction this project applies everywhere it logs one itself.

Two filters fix it. `Program.cs` sets `System.Net.Http.HttpClient` to `Warning`
in the **worker**, because worker logs reach the host already relabelled as
`Function.<name>.User` and a host.json entry would never match them. `host.json`
then sets `Function.ApnsSender` to `Warning` for the host's own pair, with
`Function.ApnsSender.User` held at `Information` so the `wake_push` line
survives — the more specific category wins.

Failures are unaffected: `Warning` and above still pass, a failed execution logs
at `Error`, and exceptions are separate telemetry that sampling never touches.

**Why the host's own chatter is held at `Warning`.** Measured on 1 December 2026,
the workspace took ~28 MB a day, and most of it was the host talking about itself:
on Flex Consumption it restarts ~160 times a day and dumps its whole configuration
each time (`OptionsLoggingService`, `Host.Startup`), every HTTP call wrote an
`Executing StatusCodeResult` line, performance counters added ~5 MB, and the
aggregated function metrics (`ApnsSender Count` and friends) flushed every 30
seconds. `host.json` now sets `default` to `Warning` (while `Function`,
`Host.Results` and `Function.ApnsSender.User` stay at `Information`, so requests
and our own lines survive), turns off `enablePerformanceCountersCollection`, and
flushes the aggregator every five minutes instead of every 30 seconds. The
`ApnsSender Count` metric stays, it just arrives in fewer, larger rows.

To confirm the filters are working, ingestion should sit far below 0.01 GB a day
per device, and a push should produce exactly one trace line:

```kusto
Usage
| where TimeGenerated > ago(2d)
| where IsBillable
| summarize GB = sum(Quantity) / 1024.0 by bin(TimeGenerated, 1d)
```

```kusto
let pushes = toscalar(traces | where timestamp > ago(6h)
    | where message startswith "wake_push" | count);
traces
| where timestamp > ago(6h)
| summarize Lines = count(), PerPush = round(count() * 1.0 / pushes, 2)
    by Category = tostring(customDimensions.Category)
| order by Lines desc
```

### APNs configuration

Token-based auth with a `.p8` key — no certificates, no yearly expiry. Set as
app settings (or Key Vault references):

| Setting | Value |
|---|---|
| `Apns__TeamId` | `UYT5K989XD` |
| `Apns__KeyId` | Key ID of the APNs key (10 chars) |
| `Apns__BundleId` | `com.marcduerst.SolarManagerWatch` |
| `Apns__P8` | The `.p8` file contents, raw PEM or base64 |

```bash
az functionapp config appsettings set \
  --name func-solarlens-upload --resource-group rg-solarlens \
  --settings "Apns__TeamId=UYT5K989XD" "Apns__KeyId=<KEY_ID>" \
             "Apns__BundleId=com.marcduerst.SolarManagerWatch" \
             "Apns__P8=$(base64 -i AuthKey_<KEY_ID>.p8)"
```

The `.p8` can only be downloaded once — keep it in the password manager. The
provider JWT is cached per worker process for ~50 minutes (Apple requires
20–60) and is only re-minted after a rejection once it is old enough, otherwise
APNs answers `TooManyProviderTokenUpdates`.

### Error handling — three classes, one poison queue

| Situation | Handling |
|---|---|
| `410 Unregistered`, `400 BadDeviceToken` | The token is dead: delete **all** schedules of that device, complete the message. No retry. |
| `429`, `5xx`, network | Re-queued by the function itself with a 45 s delay until `fireAt + 10 min`, then dropped with a warning. A late deadline push is worse than none — the device's own fallback notification has already fired. |
| Anything unexpected (bad key, wrong topic, payload bug) | The function throws; after `maxDequeueCount` (5) the runtime parks the message in the **poison queue** `apns-push-poison`. |

A message that reaches the poison queue is reported **immediately**: the
`ApnsPoison` function triggers on that queue, logs the failure at `Error` with
the schedule id and a redacted device token, and consumes the message. Its
diagnostic value is the log entry — searchable and retained — not a message
sitting in a queue waiting for someone to go looking. Poisoned pushes are never
replayed: by the time anyone reacts, they are stale.

**No batching.** One queue message is one push: a batch containing one dead
token would retry the whole batch and duplicate pushes to the healthy devices.

### Local development

The queue and table clients pin their storage service version so Azurite keeps
working when the SDK moves ahead. If a future SDK bump outruns your Azurite,
either update Azurite or start it with `--skipApiVersionCheck`.

`Microsoft.Azure.Functions.Worker.Extensions.Storage.Queues` is pinned to
**5.5.0** on purpose: 5.5.5 drags `Microsoft.Extensions.*` 10.x into the
generated host-side extension bundle, which the Functions host (shipping 9.x)
cannot load — it refuses to start with *"Could not load file or assembly
'Microsoft.Extensions.Options, Version=10.0.0.0'"*. Test locally before bumping.

```bash
# terminal 1
azurite --silent --location ./azurite --debug ./azurite/debug.log
# terminal 2
cd "Solar Lens Server/src/ImageUpload.Functions"
func start
```

Table `WakeSchedules` and queue `apns-push` are created on first use; the
poison queue is created by the runtime on demand.

## API Documentation

### POST /api/upload

Upload an image for a device.

**Request:**
```json
{
  "deviceId": "uuid-string",
  "imageType": "logo" | "background",
  "imageData": "base64-encoded-image",
  "format": "png" | "jpeg"
}
```

**Response (200 OK):**
```json
{
  "success": true,
  "message": "Image uploaded successfully",
  "deviceId": "uuid-string",
  "imageType": "logo"
}
```

**Error Responses:**
- `400 Bad Request`: Invalid input
- `429 Too Many Requests`: Rate limit exceeded
- `500 Internal Server Error`: Server error

### GET /api/check/{deviceId}

Check if an image is available for a device.

**Response (200 OK):**
```json
{
  "available": true,
  "imageType": "logo",
  "format": "png"
}
```

### GET /api/download/{deviceId}

Download and delete the image for a device.

**Response (200 OK):**
- Content-Type: `image/png` or `image/jpeg`
- Body: Image binary data
- Image is automatically deleted after download

**Error Responses:**
- `404 Not Found`: No image for this device
- `429 Too Many Requests`: Rate limit exceeded

## Development Tips

### Using JetBrains Rider

A run configuration is provided at `.run/ImageUpload.Functions.run.xml`. Open the project in Rider and run/debug using this configuration.

### Using Visual Studio Code

Install the Azure Functions extension and use F5 to run/debug.

### Environment Variables

Create a `local.settings.json` file (already exists) with your settings:

```json
{
  "IsEncrypted": false,
  "Values": {
    "AzureWebJobsStorage": "UseDevelopmentStorage=true",
    "FUNCTIONS_WORKER_RUNTIME": "dotnet-isolated",
    "BlobStorageConnectionString": "UseDevelopmentStorage=true",
    "BlobContainerName": "uploaded-images",
    "MaxFileSizeBytes": "5242880",
    "AllowedOrigins": "*",
    "RateLimitRequestsPerMinute": "10"
  }
}
```

## License

Part of Solar Lens project. See main repository for license.

## Support

For issues and questions, please open an issue in the main Solar Lens repository.
