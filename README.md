# LabLogic

LabLogic is a multi-tenant laboratory information management system (LIMS) for environmental, petrochemical and food and beverage testing laboratories. A laboratory registers itself, invites its staff, and runs samples from intake to a released Certificate of Analysis:

- Projects and samples with chain of custody details, bulk registration and QC samples.
- Results entry checked against MDL and LOQ, calculated parameters and inter-parameter validation (for example BOD against COD, ionic balance).
- A review workflow: draft, pending review, reviewed, approved.
- Reports and Certificates of Analysis exported to PDF, Excel and CSV.
- Per-laboratory configuration of departments, parameters, methods, matrices, validation and calculation rules.

Each laboratory is an `organizations` row. Every table carries an `organization_id`, and row level security limits users to their own laboratory. Roles are administrator, QA officer, lab supervisor and analyst.

The front end is React 18, TypeScript, Vite, Tailwind CSS and shadcn/ui, with TanStack Query and React Router. The back end is Supabase: Postgres, Auth, Storage and one edge function (`send-invitation`, which sends invitation emails through Resend).

More detail: [feature documentation](docs/FEATURE_DOCUMENTATION.md) and [LIMS workflow](docs/LIMS_WORKFLOW.md).

## Run it locally

You need Node.js 20 or later, Docker (Docker Desktop on Windows and macOS), and the Supabase CLI. The CLI runs through `npx`, so you don't have to install it separately.

1. Install dependencies.

   ```sh
   npm install
   ```

2. Start a local Supabase stack. This runs Postgres, Auth, Storage and the API in Docker and prints the local URLs and keys.

   ```sh
   npx supabase start
   ```

3. Build the database from `supabase/migrations`. Run this again whenever you want a clean database.

   ```sh
   npx supabase db reset
   ```

4. Point the app at the local stack. The committed `.env` points at the live project, so create `.env.local` next to it. Vite reads `.env.local` first, and git ignores it.

   ```sh
   VITE_SUPABASE_URL=http://127.0.0.1:54321
   VITE_SUPABASE_PUBLISHABLE_KEY=<the anon key printed by npx supabase status>
   ```

5. Start the dev server and open http://localhost:8080.

   ```sh
   npm run dev
   ```

6. Go to http://localhost:8080/register-lab and register a laboratory. That creates your user, the laboratory and an administrator role. Then sign in at http://localhost:8080/auth. Local Auth does not ask for email confirmation. Email it sends is caught by the local mail viewer, whose URL `npx supabase status` prints.

The database starts empty apart from reference rows that the migrations insert. Inviting staff calls the `send-invitation` edge function. To use it locally, run `npx supabase functions serve --env-file <file>` with a file that sets `RESEND_API_KEY` and `APP_URL`.

Do not run `supabase link`, `supabase db push` or any other remote command against the live project from a local checkout. See below for how the live database is changed.

## Checks

```sh
npm run lint
npx tsc --noEmit -p tsconfig.app.json
npm run test
npm run build
```

The `Database` workflow in `.github/workflows/db.yml` runs on every pull request. It starts a clean local Supabase, runs `supabase db reset`, then registers a laboratory and signs in through the Auth and REST APIs. A pull request that breaks a migration fails there.

## How the live site is deployed

- **Database, Auth, Storage and edge functions** run on Lovable Cloud, a Supabase project managed by Lovable (project ref `mixrgiygwtmygymempht`). Lovable applies schema changes when they are made in the Lovable editor, and writes each one to `supabase/migrations`. Lovable does not apply migration files that arrive from GitHub: `20260226231541_broaden_analyst_visibility.sql` was committed but never ran on the live database.
- **Code** syncs both ways between the Lovable project and the `main` branch of this repository.
- **Front end** has two deployments, both using the live project through the committed `.env`:
  - `envirolab.lovable.app` is published from the Lovable editor with its Publish button.
  - `envirolab.vercel.app` is deployed by Vercel and serves the code on `main`. `vercel.json` holds its SPA rewrite and security headers.

Database changes go in a new file under `supabase/migrations`; never edit an existing migration. Because Lovable does not run files pushed from GitHub, a new migration must also be applied to the live database through Lovable, and it should be written so that it is safe to run again.
