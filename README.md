# soildex
A soil analysis, classification, and plant compatibility rating system.

## Backend

Create a PostgreSQL database named `soildex`, then configure and start the API
from PowerShell:

```powershell
cd C:\Users\leupe\Downloads\system\soildex\backend
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install -r requirements.txt

$dbPassword = [Uri]::EscapeDataString((Read-Host "PostgreSQL password"))
$jwtSecret = python -c "import secrets; print(secrets.token_urlsafe(32))"
$adminPassword = Read-Host "Default admin password (minimum 8 characters)"
@"
DATABASE_URL=postgresql://postgres:$dbPassword@localhost:5432/soildex
JWT_SECRET_KEY=$jwtSecret
DEFAULT_ADMIN_USERNAME=admin
DEFAULT_ADMIN_EMAIL=admin@soildex.local
DEFAULT_ADMIN_PASSWORD=$adminPassword
"@ | Set-Content -Encoding ascii .env

python -m uvicorn main:app --reload
```

The API creates its tables and seeds the configured admin on startup. Keep
`.env` private; registration creates `user` accounts. Only an admin can change
roles, and the available roles are `user`, `expert`, and `admin`.

### Cabadbaran demo data

Use a development database, then from the `backend` directory set a shared
password for the six demo accounts and run the idempotent seeder:

```powershell
$env:DEMO_USER_PASSWORD = Read-Host "Demo account password (8-72 characters)"
python seed_demo.py
Remove-Item Env:DEMO_USER_PASSWORD
```

The seeder creates any missing tables, six demo farmer/agronomist accounts, and
42 approved geocoded scans across seven Cabadbaran barangays. Re-running it
skips already-seeded accounts and scans. The accounts all use the supplied
password; do not use this seeder against a production database.

### Existing PostgreSQL database

`create_all()` creates missing tables but does not update an existing `users`
table. Before starting the updated API against an existing database, run this
migration once in that database (for example, in `psql`). It supports databases
where the role column is missing or still contains the old `farmer` value:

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

For a disposable local database, an alternative is to drop and recreate it
before starting the API; this deletes all users and soil scans.

### Test the API in `/docs`

Open `http://127.0.0.1:8000/docs`. Register a normal account with
`POST /auth/register`; the request has no `role` field and the response should
show `"role": "user"`. Supplying a `role` field during registration is rejected.
Log in with `POST /auth/login`, copy the `access_token`, and click **Authorize**
to enter the token (without the `Bearer ` prefix).

As the seeded admin, check `GET /admin/users` for each user's `id`, `username`,
`email`, and `role`. Use `PATCH /admin/users/{user_id}/role` with a body such as
`{"role": "expert"}` to update a role. Valid values are `user`, `expert`, and
`admin`; any other value returns `422`. A non-admin token receives `403`, and
an unknown user ID receives `404`. The existing `/rate-soil`, `/scans`, and
`/auth/*` endpoints retain their behavior.
