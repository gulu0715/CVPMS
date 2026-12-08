# CVPMS Database Setup Guide

This guide explains how to create and prepare the CVPMS database from a new Supabase project. It is written for a new developer, lecturer or evaluator who needs to understand the setup from the beginning.

## 1. Project and database overview

CVPMS (Community Visitor and Parcel Management System) uses **Supabase PostgreSQL** as its backend database. Supabase also provides Authentication, the REST Data API, Row Level Security (RLS), database functions and an Edge Function.

The database is managed through SQL migration files in `supabase/migrations/`. Run these migrations in their filename order with the Supabase CLI. Do not copy and run selected migration files manually or change their order.

### Final database size

The final CVPMS design contains **22 application-owned entities**:

- 21 tables in the exposed `public` schema.
- 1 protected table in the private `app_private` schema.
- Supabase's `auth.users` table is managed by Supabase Authentication. It is linked to CVPMS Profiles, but it is an external Supabase table and is **not counted** as a CVPMS entity.

The final count is 22, not 23. The earlier 23-entity design included a separate Unit Access Key rate-limit table. The final design records rate-limit attempts in `audit_logs`, so a separate rate-limit entity is no longer required.

### The 22 entities

| No. | Entity | PostgreSQL table | Main purpose |
|---:|---|---|---|
| 1 | Profiles | `public.profiles` | User profile, role and account status |
| 2 | ResidentialUnits | `public.residential_units` | Block, floor and unit information |
| 3 | UnitMemberships | `public.unit_memberships` | Resident-to-Unit membership |
| 4 | VisitorPreApprovals | `public.visitor_pre_approvals` | Visitor pre-approval requests |
| 5 | VisitorPasses | `public.visitor_passes` | Expiring, one-time visitor QR passes |
| 6 | VisitorRecords | `public.visitor_records` | Visitor gate records |
| 7 | VisitorRecordCheckIns | `public.visitor_record_check_ins` | Visitor check-in event details |
| 8 | VisitorRecordCheckOuts | `public.visitor_record_check_outs` | Visitor check-out event details |
| 9 | Parcels | `public.parcels` | Parcel information |
| 10 | ParcelReceivers | `public.parcel_receivers` | Staff member who received a parcel |
| 11 | ParcelRecipients | `public.parcel_recipients` | Resident who owns a parcel |
| 12 | ParcelCollectionCredentials | `public.parcel_collection_credentials` | Hashed personal collection OTP |
| 13 | ParcelCollections | `public.parcel_collections` | Successful collection event |
| 14 | ParcelCollectionCollectors | `public.parcel_collection_collectors` | Person who physically collected a parcel |
| 15 | ParcelCollectionVerifiers | `public.parcel_collection_verifiers` | Staff member who verified collection |
| 16 | ParcelNotifications | `public.parcel_notifications` | Private parcel notifications |
| 17 | ParcelShares | `public.parcel_shares` | Parcel sharing and revocation records |
| 18 | ParcelShareOwners | `public.parcel_share_owners` | Owner side of a parcel share |
| 19 | ParcelShareRecipients | `public.parcel_share_recipients` | Delegate side of a parcel share |
| 20 | UserNotifications | `public.user_notifications` | User notification inbox |
| 21 | AuditLogs | `public.audit_logs` | Business and security audit history |
| 22 | RegistrationAccessKeys | `app_private.registration_access_keys` | Protected Unit Access Key records |

Each CVPMS entity has its own single-column primary key. Foreign keys connect the entities and maintain referential integrity. The database uses normalized relationship tables to keep facts such as parcel receivers, recipients, collectors, verifiers and share participants in their proper tables.

For the complete ERD, primary keys, relationships and design notes, see [DATABASE_ERD.md](../docs/DATABASE_ERD.md).

## 2. Software required

For the hosted database setup:

1. A Supabase account.
2. Git.
3. Supabase CLI (use a current CLI version; this guide uses the current `--remote` command style).
4. A terminal such as Windows PowerShell, macOS Terminal or Linux shell.

For local database testing, install Docker Desktop as well. The Supabase CLI uses Docker to run the local PostgreSQL and Supabase services.

## 3. Get the project source code

Clone the repository and open its root folder:

```bash
git clone https://github.com/gulu0715/CVPMS.git
cd CVPMS
```

The important database folders are:

```text
CVPMS/
├── supabase/
│   ├── config.toml
│   ├── migrations/       # Ordered database schema changes
│   ├── functions/        # Server-side Edge Functions
│   ├── tests/            # Database and security tests
│   ├── first_admin_bootstrap.sql
│   ├── verification.sql
│   └── realtime_publication.sql
└── docs/
    ├── DATABASE_ERD.md
    ├── DATABASE_AND_MODULES.md
    └── RPC_REFERENCE.md
```

## 4. Create a new Supabase project

1. Sign in to the [Supabase Dashboard](https://supabase.com/dashboard).
2. Create a new project in your Supabase organisation.
3. Give the project a name, choose a database password and select a suitable region.
4. Wait for the project and its PostgreSQL database to finish provisioning.
5. Save the project reference (Project Ref) and database password securely.

Use a **new, empty Supabase project** for the complete first-time setup described below. Do not use an existing production project as a test database.

## 5. Connect the repository to Supabase

Open a terminal at the repository root.

Check that the Supabase CLI is installed:

```bash
supabase --version
```

Sign in to the CLI:

```bash
supabase login
```

Link the local repository to the new Supabase project. Replace the placeholder with the Project Ref shown in the Supabase Dashboard:

```bash
supabase link --project-ref <PROJECT_REF>
```

Enter the database password when the CLI asks for it.

## 6. Apply the database migrations

The migration files create the database schema, relationships, constraints, indexes, triggers, database functions and RLS policies.

First, preview the migrations that will be applied:

```bash
supabase db push --dry-run --remote=<PROJECT_REF>
```

Check that the target is the new project and that the pending migrations belong to this CVPMS repository. Then apply them:

```bash
supabase db push --remote=<PROJECT_REF>
```

The CLI applies pending migration files in timestamp order and records successful versions in `supabase_migrations.schema_migrations`. This keeps the database change history traceable.

**Important migration notes:**

- The migration `20261110140722_cvpms_core_schema_and_rls.sql` is a reconstructed cumulative baseline for a clean database replay. It is included so a new local or empty hosted database can be rebuilt from the repository.
- The following historical marker migrations contain no-op SQL because their cumulative schema changes are already included in that baseline.
- Apply all migrations through the CLI. Do not run only the baseline file and assume the final database is ready.
- Do not manually edit migration files that have already been applied to a shared database. Add a new forward migration for later schema changes.
- **Never run `supabase db reset --remote` against a database containing real data.** A remote reset is destructive.
- The existing CVPMS hosted project already has its own migration history. Do not treat it as a blank project or replay the reconstructed baseline against it. For an existing project, inspect its migration history and follow [SUPABASE_MIGRATION_HISTORY.md](../docs/SUPABASE_MIGRATION_HISTORY.md) before making any change.

## 7. Apply the Supabase project configuration

The repository's `supabase/config.toml` contains the CVPMS settings for the Resident Registration Edge Function and email authentication.

Apply the repository configuration to the linked new project:

```bash
supabase config push --project-ref <PROJECT_REF>
```

The relevant settings are:

- Email sign-up is enabled.
- Email confirmation is disabled because CVPMS uses email as a login identifier and does not require a confirmation-email step.
- The `resident-registration` Edge Function has JWT verification disabled at the gateway. The function performs its own input validation, Unit Access Key validation and rate limiting. Do not remove these server-side checks.

## 8. Deploy the Resident Registration Edge Function

Resident registration and Unit Access Key resolution use the trusted server-side function in:

`supabase/functions/resident-registration/index.ts`

Deploy it to the new project:

```bash
supabase functions deploy resident-registration --project-ref <PROJECT_REF>
```

The function uses Supabase-provided environment variables for the project URL and API keys. It uses the server-side service-role credential for privileged Auth and database operations. Do not copy a service-role or secret key into the Android application, a public repository or a normal user device.

The function must be deployed after the database migrations because it calls database RPCs created by those migrations.

## 9. Enable Realtime tables

CVPMS uses Realtime for selected updates. For a **new** project, open Supabase Dashboard → SQL Editor and run the statements in:

`supabase/realtime_publication.sql`

This adds the following tables to the `supabase_realtime` publication:

- `public.parcel_notifications`
- `public.parcels`
- `public.visitor_records`

Run this setup once. If a table is already included in the publication, do not add it again. This file is a setup reference and is not a normal repeatable migration.

## 10. Create the first Admin account

A new database has no CVPMS Admin account. The first Admin must be bootstrapped once.

1. Open Supabase Dashboard → Authentication → Users.
2. Create the first Auth user with the email address that will be used to sign in to CVPMS. Set a secure password and make sure the user is confirmed.
3. The database's Auth trigger creates the matching row in `public.profiles`.
4. Open `supabase/first_admin_bootstrap.sql`.
5. Replace `REPLACE_WITH_YOUR_LOGIN_EMAIL` with the exact email address used in step 2.
6. Run the SQL in Supabase SQL Editor.

The script changes that user's `app_role` to `admin` and `account_status` to `active`. It should return exactly one row. If it returns zero rows, check that the Auth user exists and that the matching Profile was created.

Do not give the service-role key to the Admin or store it in the app.

After signing in as Admin, use the CVPMS application to create Residential Units. The server generates a Unit Access Key for each Unit. Residents can register independently with the active key for their Unit.

## 11. Configure the Android application

To connect the Android app to the new Supabase project, obtain the project URL and publishable API key from the Supabase Dashboard.

In the local `android/local.properties` file, set:

```properties
supabase.url=https://<PROJECT_REF>.supabase.co
supabase.publishableKey=<YOUR_SUPABASE_PUBLISHABLE_KEY>
```

Replace both placeholders with the values from the new project. Keep `local.properties` out of Git.

The Android app uses a publishable key. A publishable key is designed for client use with RLS enabled. Never use a service-role or secret key in this file.

## 12. Verify the database

### 12.1 Check migration status

Run:

```bash
supabase migration list --remote=<PROJECT_REF>
```

The local and remote migration versions should be in sync after all migrations have been applied.

### 12.2 Check tables and RLS

Open Supabase Dashboard → SQL Editor. Open and run:

`supabase/verification.sql`

This read-only script checks:

- The number of public base tables.
- The number of public tables with RLS enabled.
- The number of RLS policies.
- Whether direct table grants exist for the `anon` role.
- The current Profile counts by application role and account status.

The final application schema should contain 21 public CVPMS entities and one private `app_private.registration_access_keys` entity. All exposed public entity tables must have RLS enabled. The private key table must not be directly readable by client roles.

### 12.3 Check the ERD and primary keys

Use [DATABASE_ERD.md](../docs/DATABASE_ERD.md) to compare the final entity list and relationships. The database test suite also includes contracts for the 22 entity primary keys, foreign keys, relationship normalization, nullability and 3NF requirements.

## 13. Optional: run the database locally

Local testing is recommended before changing a shared or hosted database. Make sure Docker Desktop is running.

At the repository root:

```bash
supabase start
supabase db reset
supabase test db
```

- `supabase start` starts the local Supabase services.
- `supabase db reset` rebuilds the **local** database from the migration files.
- `supabase test db` runs the pgTAP SQL tests in `supabase/tests/` against the local database.

To stop the local services:

```bash
supabase stop
```

### Optional local demo data

The files `supabase/seed_demo_data.sh` and `supabase/test_seed.sql` create disposable test accounts and sample records. They are for a local Supabase instance only. The script deliberately refuses hosted Supabase URLs.

Use the local demo-data process in [TEST_DATA_GUIDE.md](../docs/TEST_DATA_GUIDE.md) when sample Admin, Guard and Resident accounts are needed. Never run local test fixtures against a production or shared database.

## 14. Database security rules

- RLS is enabled for every exposed public entity table.
- Residents can access their own parcel records and parcels explicitly shared with them, subject to the active membership rules.
- Unassigned parcels are staff-only.
- Parcel notifications are limited to their intended recipient.
- Unit Access Key records are stored in the private `app_private` schema and are accessed through authorised server-side functions.
- Collection OTP values are stored as hashes in the credential table. The plaintext OTP is not exposed to Guards.
- Sensitive changes use authorised database RPCs or the trusted Edge Function.
- Never commit database passwords, service-role keys, secret API keys, user passwords or real user data.

## 15. Related documentation

| Document | Description |
|---|---|
| [DATABASE_ERD.md](../docs/DATABASE_ERD.md) | Final 22-entity ERD, primary keys, relationships and database notes |
| [DATABASE_AND_MODULES.md](../docs/DATABASE_AND_MODULES.md) | Mapping between the six system modules and database operations |
| [RPC_REFERENCE.md](../docs/RPC_REFERENCE.md) | Database RPC functions used by the application |
| [SUPABASE_MIGRATION_HISTORY.md](../docs/SUPABASE_MIGRATION_HISTORY.md) | Migration history and hosted database notes |
| [TEST_DATA_GUIDE.md](../docs/TEST_DATA_GUIDE.md) | Local-only demo accounts and test data |
| [ANDROID_SUPABASE_INTEGRATION.md](../docs/ANDROID_SUPABASE_INTEGRATION.md) | Android and Supabase integration details |

## 16. Official references

- [Supabase Dashboard](https://supabase.com/dashboard)
- [Supabase CLI installation](https://supabase.com/docs/guides/cli)
- [Supabase database migrations](https://supabase.com/docs/guides/local-development/database-migrations)
- [Supabase CLI reference](https://supabase.com/docs/reference/cli/introduction)
- [Supabase Edge Function secrets](https://supabase.com/docs/guides/functions/secrets)
