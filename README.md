# SoilDex

SoilDex is a Flutter mobile/web application and FastAPI service for recording
soil readings, viewing crop suitability, and sharing reviewed, geocoded scans
from Cabadbaran City.

## Features

- Manual soil readings and an optional location pin with tap, drag, GPS, and
  bounded map zoom controls.
- Soil-only scans, private My Logs, scan detail and review status.
- Precomputed `crop_ratings` stored with each scan for fast crop filtering and
  rankings without rerunning the rating model when users change a filter.
- The current crop catalog contains **16 crops** grouped as `cereal`, `legume`,
  and `vegetable`. This includes the existing Sorghum and Soybean entries.
- Cabadbaran City heatmap with crop/category, date, and micro-zone views.
- A user-accessible methodology view describing crop scoring, model training,
  stored ratings, and the absence of a computed confidence probability.
- A one-time Likert feedback survey offered after the first scan to the first
  20 registered users, with private responses and admin-only analytics/control.
- In-app notifications, issue reports, review queues, paginated admin/expert
  lists, and audit history.
- Role-based access control for `user`, `expert`, and `admin`; the API enforces
  permissions independently of the Flutter controls.

The BLE probe integration is currently an unavailable interface placeholder
until its packet format and hardware are defined. The soil-photo toggle is
explicitly simulated; camera/gallery capture is not implemented.

## Architecture

```text
Flutter app (lib/)
  screens/       responsive auth, dashboard, scan, log, heatmap, and role views
  widgets/       shared badges, pagination, map controls, and survey prompt
  models/        API records, validated readings, and survey analytics
  services/      API client and soil-probe source interfaces
  config/        API_BASE_URL build configuration
        │ HTTPS / JSON + bearer JWT
        ▼
FastAPI backend (backend/)
  main.py        routes, RBAC, scan workflow, crop-rating orchestration
  crops.py       catalog, crop profiles, and suitability calculations
  survey.py      registration cohort, one-time invitations, and aggregation
  db.py          environment loading, PostgreSQL, PostGIS, schema upgrades
  models.py      SQLAlchemy users, scans, survey, notifications, and audit data
        │
        ▼
Supabase PostgreSQL + PostGIS
  soil_scans.crop_ratings: JSONB, precomputed for all catalog crops
```

Changing the selected crop on a saved scan or heatmap uses stored ratings; it
does not call the soil-rating model. The PostGIS point and numeric latitude /
longitude fields support location queries and map rendering. Existing JSON
`crop_ratings` columns are upgraded to JSONB by backend startup.

## Methodology and feedback survey

The dashboard links to **Methodology & Model** for a user-facing explanation of
the scoring pipeline. The backend training script uses the four soil features
and one-hot plant-category columns, an 80/20 split with seed 42, and a
scikit-learn `RandomForestRegressor` (50 trees, maximum depth 12); it serializes
the estimator and feature-column order with joblib. At scan time the service
uses the predicted category score for 30% of each crop rating and a
crop-specific environmental score for 70%, followed by documented stress
caps. All crop ratings are stored with the scan and reused for filtering and
ranking. The regressor calls `predict()` and does not compute calibrated
probabilities or confidence; suitability scores are ratings, not success
probabilities.

Self-registered accounts receive a persistent registration order. Only
registrations 1–20 can receive a one-time survey invitation, and only after
their first scan is saved (private or submitted for review). A dismiss or
submission is persisted and prevents another prompt. Anonymous scans and
accounts outside the cohort are not invited. The admin **Survey Analytics**
view is protected by backend admin-role checks and summarizes cohort size,
completion rate, per-question averages/distributions, and recent responses.
Survey comments and individual answers are only returned by the admin
analytics endpoint.

The persisted `accept_new_survey_responses` setting controls new invitations.
Turning off **Stop Giving Survey to New Users** immediately prevents new
invitations. A user who already received an invitation may still complete or
dismiss it. The relevant routes are `GET /survey/status`,
`POST /survey/dismiss`, `POST /survey/responses`,
`GET /admin/survey/analytics`, and `PATCH /admin/survey/settings`; all survey
routes require authentication, and both admin routes require the `admin` role.

## Requirements

- Flutter SDK with the Dart SDK constraint in `pubspec.yaml` (`^3.13.5`).
- Python 3.11 or newer.
- A PostgreSQL database with PostGIS (Supabase is the hosted option used by
  this project).
- Android Studio / Android SDK for APK builds; Google Chrome for local web
  development.

## Backend setup

### Supabase database

1. Create a Supabase project and database.
2. Enable the **PostGIS** extension from the Supabase Database / Extensions
   page, or run `CREATE EXTENSION IF NOT EXISTS postgis;` with a database role
   that has permission to enable it.
3. Copy the PostgreSQL connection URI from Supabase. Use a URL-encoded database
   password and SSL (`sslmode=require`) for hosted connections. Set it as
   `DATABASE_URL`; do not commit it.

The API creates missing tables, ensures PostGIS is available, adds or upgrades
crop metadata columns, and backfills a persistent registration order for
existing user/expert accounts during startup. Survey responses and invitation
states are stored in dedicated PostgreSQL tables. `create_all()` does not
migrate older `users` role columns. For a database that predates RBAC, apply
the existing-user migration below once before deployment:

```sql
ALTER TABLE users
    ADD COLUMN IF NOT EXISTS role VARCHAR(20) NOT NULL DEFAULT 'user';

UPDATE users
SET role = 'user'
WHERE role IS NULL OR role NOT IN ('user', 'expert', 'admin');

ALTER TABLE users ALTER COLUMN role SET DEFAULT 'user';
ALTER TABLE users ALTER COLUMN role SET NOT NULL;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conname = 'ck_users_role'
          AND conrelid = 'users'::regclass
    ) THEN
        ALTER TABLE users
            ADD CONSTRAINT ck_users_role
            CHECK (role IN ('user', 'expert', 'admin'));
    END IF;
END
$$;
```

### Run locally

```powershell
cd C:\path\to\soildex\backend
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install -r requirements.txt
Copy-Item .env.example .env
```

Edit `backend/.env` with values for:

| Variable | Required | Purpose |
| --- | --- | --- |
| `DATABASE_URL` | Yes | PostgreSQL/Supabase connection URI |
| `JWT_SECRET_KEY` | Yes | Random signing key of at least 32 UTF-8 bytes |
| `DEFAULT_ADMIN_USERNAME` | Yes | Username seeded as the initial admin |
| `DEFAULT_ADMIN_EMAIL` | Yes | Email seeded as the initial admin |
| `DEFAULT_ADMIN_PASSWORD` | Yes | Initial admin password (8–72 UTF-8 bytes) |
| `CORS_ORIGINS` | Recommended | Comma-separated web-app origins; `*` is for local/demo use only |
| `ACCESS_TOKEN_EXPIRE_MINUTES` | No | JWT lifetime; defaults to 60 minutes |

Generate a signing secret without putting it in source control:

```powershell
python -c "import secrets; print(secrets.token_urlsafe(48))"
```

Set `CORS_ORIGINS` to the exact deployed web origin(s), without a trailing
slash. Flutter mobile requests do not use browser CORS, but the web app does.
The checked-in `.env.example` contains placeholders only; keep `.env` private.

Start the API from the `backend` directory:

```powershell
python -m uvicorn main:app --reload
```

Check `http://127.0.0.1:8000/health` and open
`http://127.0.0.1:8000/docs` for the interactive API documentation.
Registration creates a `user` account; only an admin can promote accounts.

### Optional Cabadbaran demo data

Use a development database only. The additive seeder reuses existing records
and creates seven demo accounts (farmers, experts, and an admin) and 42
approved, geocoded scans across seven Cabadbaran barangays. Each demo account
uses the one password supplied for the run:

```powershell
$env:DEMO_USER_PASSWORD = Read-Host "Demo password (8–72 characters)"
python seed_demo.py
Remove-Item Env:DEMO_USER_PASSWORD
```

Do not run the demo seeder against production data.

## Render deployment

1. Create a Render **Web Service** connected to this repository.
2. Set **Root Directory** to `backend`.
3. Set **Build Command** to `pip install -r requirements.txt`.
4. Set **Start Command** to `uvicorn main:app --host 0.0.0.0 --port $PORT`.
5. Add the environment variables from the table above in Render's environment
   settings. Use the Supabase connection URI, a newly generated JWT secret,
   unique admin credentials, and the exact Flutter web origin in
   `CORS_ORIGINS`.
6. Deploy, then check `https://<your-render-service>/health` and `/docs`.

The backend expects the working directory to be `backend`; this also makes the
bundled `soil_rating_model.joblib` resolve correctly. Free hosted services may
sleep between requests. The Flutter API client has a timeout and displays a
retry message for cold starts or offline connections.

## Flutter setup and run

Run commands from the repository root (the Flutter app with the backend is at
the root; `soildex_app/` is an unused generated starter project).

```powershell
cd C:\path\to\soildex
flutter pub get
flutter analyze
flutter test
```

For Flutter web against a local API:

```powershell
flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8000
```

For an Android emulator against a local API, start Uvicorn listening on
`0.0.0.0` and use the emulator host alias:

```powershell
python -m uvicorn main:app --host 0.0.0.0 --port 8000
flutter run -d android --dart-define=API_BASE_URL=http://10.0.2.2:8000
```

For physical devices and release builds, use the HTTPS Render API URL. The
`API_BASE_URL` value is compiled into the Flutter build; changing it requires a
new build. Debug builds default to `127.0.0.1`; release builds require an
explicit value. Set it to the backend root URL (not an `/api` or `/auth` route
prefix); the client removes trailing slashes and accidental terminal `/api` or
`/auth` segments because the FastAPI auth routes are mounted at `/auth/login`
and `/auth/register`.

## Build web and Android APK

Replace the example host with the deployed HTTPS API origin:

```powershell
flutter build web --release `
  --dart-define=API_BASE_URL=https://YOUR-RENDER-SERVICE.onrender.com
```

Web output is written to `build/web/`; publish that directory using your
approved static-web host and include its origin in backend `CORS_ORIGINS`.

Release APK signing must use a private keystore. The Gradle release build reads
these environment variables and deliberately does not fall back to the debug
keystore:

- `SOILDEX_ANDROID_KEYSTORE_PATH`
- `SOILDEX_ANDROID_KEY_ALIAS`
- `SOILDEX_ANDROID_KEYSTORE_PASSWORD`
- `SOILDEX_ANDROID_KEY_PASSWORD`

Create and store the keystore outside the repository. Supply the values through
your local shell or CI secret store, then build:

```powershell
$apiBaseUrl = Read-Host "Render backend root URL"
if ($apiBaseUrl -match 'YOUR-FASTAPI-SERVICE|YOUR-RENDER-SERVICE|placeholder') {
  throw 'Replace the example host with the real Render service hostname.'
}
$requiredSigningVariables = @(
  'SOILDEX_ANDROID_KEYSTORE_PATH',
  'SOILDEX_ANDROID_KEY_ALIAS',
  'SOILDEX_ANDROID_KEYSTORE_PASSWORD',
  'SOILDEX_ANDROID_KEY_PASSWORD'
)
$missingSigningVariables = $requiredSigningVariables | Where-Object {
  [string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable($_))
}
if ($missingSigningVariables) {
  throw "Set the release signing variables first: $($missingSigningVariables -join ', ')"
}
flutter build apk --release "--dart-define=API_BASE_URL=$apiBaseUrl"
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`. Never
commit the keystore or signing passwords. Before store distribution, replace
the template Android application ID (`com.example.soildex`) with a unique
organization-owned ID, configure the final app icon/version, and verify the
release key can install and update the intended package.

## Quality checks

```powershell
flutter analyze
flutter test
cd backend
python -m pip install -r requirements-dev.txt
ruff check .
python -m compileall -q .
python -m unittest discover -s tests -v
```

## Presentation screenshots and demo notes

Add reviewed, non-sensitive screenshots under `docs/screenshots/`, such as:

- `dashboard.png` — primary actions and role-grouped controls.
- `new-scan.png` — soil-only form and coordinate map.
- `heatmap.png` — crop/time filters and Cabadbaran pins.
- `review-queue.png` — expert approval status and actions.

After adding each image, embed it here with Markdown, for example:
`![SoilDex dashboard](docs/screenshots/dashboard.png)`. Remove personal data
and tokens from screenshots.

### Team demo notes

- Presenters and roles: _add names and responsibilities_
- Demo environment/API URL: _use a non-secret hosted URL_
- Demo accounts: _create accounts through the setup process; share passwords
  outside the repository_
- Walkthrough: register/login → soil-only scan → place a map pin → My Logs and
  detail status → crop-filtered heatmap → expert review/issue queue → admin
  roles/audit trail.
- Known limitations to disclose: BLE packet support is pending; photo capture
  is simulated; map tiles and GPS require network/device permissions.
- Questions and follow-up actions: _record during rehearsal_
