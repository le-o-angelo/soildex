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
`.env` private; registration creates farmer accounts, and admin access is
restricted to the seeded admin account.
