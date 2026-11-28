# Archivalia Academic E-Library

Spring Boot 3 / Java 25 LTS microservices for catalog search and digital borrowing:

- **API Gateway** (`8080`): central routing, JWT validation, and role-based book administration.
- **Web application**: responsive browser UI served by the API Gateway at `http://localhost:8080/`.
- **Auth Service**: user registration/login, BCrypt password hashes, JWT issuance, optional environment-provisioned admin.
- **Book Service**: catalog search and copy inventory with idempotent internal reservations/releases.
- **Borrow Service**: authenticated user loan listing, checkout, and return orchestration.
- **Fine Service**: idempotent overdue-fine assessment and per-user fine history.
- **Discovery Server** (`8761`): Eureka registry and dashboard at `http://localhost:8761`. Services register their reachable IP addresses; the gateway and inter-service clients discover services by name.
- **PostgreSQL**: separate schema per data-owning service.

## Microservices, security, and CRUD

The API Gateway routes requests to Eureka service IDs using Spring Cloud LoadBalancer (`lb://auth-service`, `lb://book-service`, `lb://borrow-service`, and `lb://fine-service`). Borrow Service also uses a load-balanced `RestClient` for Book and Fine Service calls. The default load-balancer strategy distributes requests across healthy registered instances; Book Service can be scaled with Docker Compose as shown below.

JWT registration and login are public. Registration and login accept a username or email identifier (`username` or `email` JSON field); identifiers are trimmed and matched case-insensitively, and duplicate identifiers are rejected. The gateway validates bearer tokens for other API routes, forwards the authenticated user and role headers, and restricts book creation, updates, deletion, and administrator login-history access to admins. Successful administrator logins are recorded by Auth Service; admins can view the latest 100 events in the **Admin login history** tab or through `GET /api/admin/login-history`. New registrations receive the `USER` role. Configure `ADMIN_USERNAME` and a strong `ADMIN_PASSWORD` of at least 12 characters to provision an administrator.

Book Service exposes full catalog CRUD: search/list and get by ID, create, update, and delete. It seeds 12 public-domain classics and 42 additional titles (54 total) from `book-service/src/main/resources/data.sql` at startup, skipping titles already present. Every catalog item receives a locally generated, title- and author-labeled SVG cover at `/api/books/{id}/cover.svg`; the web application uses it in catalog/search cards, book details, borrowing history, and fine history. The current catalog schema stores each book's title, author, and available-copy count; richer sample metadata is available in the separate `sample-library-books.json`, `.csv`, and `.sql` files. Admins can also add up to 500 books in one atomic batch from the website using **Add a book → Add another book** or by importing a CSV file with `title`, `author`, and `availableCopies` columns. The website provides a downloadable CSV template. The API also supports `POST /api/books/batch` with `{"books":[{"title":"...","author":"...","availableCopies":3}]}`. Borrow Service exposes checkout, per-user listing, and return operations; Fine Service exposes per-user fine history and internal idempotent assessment. Borrow and fine records use lifecycle operations instead of unrestricted updates/deletes so inventory and fine calculations remain consistent.

## Run with Docker Compose

Requires Docker Compose v2. Create a local environment file and replace every example secret:

```powershell
Copy-Item .env.example .env
# Edit .env; use a random JWT_SECRET of 32+ bytes and strong passwords.
docker compose up --build -d
docker compose ps
```

Only the API Gateway and Eureka dashboard are exposed. Service-to-service endpoints are internal to the Compose network. Set `ADMIN_USERNAME` and `ADMIN_PASSWORD` before starting; the configured admin is created at auth-service startup. Registration always creates a regular `USER`.

To scale a service for load-balanced instances:

```powershell
docker compose up --build -d --scale book-service=2
```

Stop services with `docker compose down`; add `-v` only when intentionally deleting the database volume.

## API

Open `http://localhost:8080/` for the web application. It supports registration/login, catalog search, admin book management, borrowing, returns, and fine history. API routes are under `/api`; use the paths below for direct API requests. Gateway information is available at `/api/info`.
The page styles, scripts, and generated SVG book covers are served locally, so the web application has no external asset or CDN dependency. Restart/rebuild the API Gateway and Book Service after updating the project to load the new UI and cover endpoint.

Base URL: `http://localhost:8080`. Except for registration/login, send `Authorization: Bearer <accessToken>`. The gateway injects identity headers after validating the signed token; clients must not call internal service endpoints.

| Method | Path | Access | Purpose |
|---|---|---|---|
| POST | `/api/auth/register` | Public | Register a regular user: `{"username":"reader1","password":"password123"}` (or supply the identifier as `email`) |
| POST | `/api/auth/login` | Public | Login; returns `accessToken`, `tokenType`, username and role |
| GET | `/api/books?query=history` | USER/ADMIN | Search titles/authors; empty query lists all books |
| GET | `/api/books/{id}` | USER/ADMIN | Read a catalog item and live available-copy count |
| GET | `/api/books/{id}/cover.svg` | Public | Load the locally generated SVG cover for a catalog item |
| POST | `/api/books` | ADMIN | Add `{"title":"...","author":"...","availableCopies":3}` |
| PUT | `/api/books/{id}` | ADMIN | Update catalog item |
| DELETE | `/api/books/{id}` | ADMIN | Delete catalog item |
| POST | `/api/borrows` | USER/ADMIN | Borrow: `{"bookId":1}` |
| GET | `/api/borrows/me` | USER/ADMIN | Current user's loan history and active loans |
| POST | `/api/borrows/{borrowId}/return` | USER/ADMIN (owner) | Return a loan, release copy, assess fine |
| GET | `/api/fines/me` | USER/ADMIN | Current user's assessed fines |

Default loan period is 14 days; set `LOAN_PERIOD_DAYS` to change it. Fines are calculated at `FINE_DAILY_RATE` per overdue calendar day (default `0.50`), and only positive fines are stored with status `UNPAID`. Dates returned by the APIs are ISO-8601.

## Example

```powershell
$user = Invoke-RestMethod -Method Post http://localhost:8080/api/auth/register `
  -ContentType 'application/json' -Body '{"username":"reader1","password":"password123"}'
$headers = @{ Authorization = "Bearer $($user.accessToken)" }
Invoke-RestMethod http://localhost:8080/api/books -Headers $headers
Invoke-RestMethod -Method Post http://localhost:8080/api/borrows -Headers $headers `
  -ContentType 'application/json' -Body '{"bookId":1}'
```

## Local development and tests

With Maven 3.9+ and Java 25+, run `mvn test` from the repository root. Auth Service uses a local file-backed H2 database at `auth-service/data/authdb`, so registered users survive service restarts. Other services default to isolated in-memory H2 databases. Docker Compose uses PostgreSQL. Set `JWT_SECRET` to the same value for Auth Service and API Gateway, and use a unique secret before running locally. For production, configure secrets through a secret manager rather than committing `.env`.

To start the full application in VS Code, run the **Run all microservices locally (Java 25)** task. It starts Eureka and all five application services using the local H2 databases. Open the Eureka dashboard at `http://localhost:8761` and send API requests through `http://localhost:8080`. Terminate the running service tasks in VS Code to stop them.

The borrow workflow reserves stock using an atomic conditional database update, and its stock reservation key makes retries safe. Fine assessment is idempotent per borrow. Service calls use Eureka names and Spring Cloud LoadBalancer; only the gateway port is public in the provided deployment.
