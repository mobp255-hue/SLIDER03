# SLIDE Admin Web

A browser-based operations dashboard for the existing SLIDE Supabase project. This is an additional web interface; it does not replace the Flutter application in \`app/\`.

## Development in GitHub Codespaces

1. Open the [SLIDER03 repository](https://github.com/mobp255-hue/SLIDER03).
2. Select branch \`build/slide-platform\`.
3. Click **Code → Codespaces → Create codespace on build/slide-platform**.
4. The dev container installs the Node dependencies.
5. In the Codespaces terminal:

   \`\`\`bash
   cd admin-web
   cp .env.example .env.local
   \`\`\`

6. Edit \`.env.local\` and set the existing Supabase project URL and its **anon/publishable key**.
7. Start the dashboard:

   \`\`\`bash
   npm run dev
   \`\`\`

8. Open forwarded port **5173**.

## Supabase configuration

Use the existing SLIDE Supabase project. The browser app uses only:

- \`VITE_SUPABASE_URL\`
- \`VITE_SUPABASE_ANON_KEY\`

Never put a Supabase service-role key in this project, Codespaces secrets exposed to Vite, or browser code. The anon/publishable key is designed for client use; database RLS and existing admin RPC checks must protect every operation.

Sign-in is restricted in the UI to accounts with \`admin\` or \`super_admin\` in \`public.user_roles\`. This UI check is not a substitute for backend authorization. Existing RPCs such as \`admin_set_driver_status\`, \`admin_review_document\`, \`admin_upsert_pricing_rule\`, \`admin_update_setting\`, and \`admin_assign_driver\` remain the authority for privileged changes.

## Free hosting with GitHub Pages

This repository is public, so GitHub Pages is available on GitHub Free. To publish:

1. In repository **Settings → Secrets and variables → Actions**, add:
   - \`VITE_SUPABASE_URL\`
   - \`VITE_SUPABASE_ANON_KEY\`
2. In **Settings → Pages**, set **Build and deployment → Source** to **GitHub Actions**.
3. Push changes to \`admin-web/\` on \`build/slide-platform\`. The workflow builds and publishes the dashboard.
4. The project site URL will be \`https://mobp255-hue.github.io/SLIDER03/\`.

The site is publicly reachable, but the dashboard requires an authorised Supabase administrator login. Do not publish private keys, service-role credentials, or private operational data in the static bundle.

## Important launch checks

- Confirm the production Supabase project has the repository migrations and Beitbridge seed data applied.
- Confirm the initial launch area is Beitbridge and only passenger ride services are enabled.
- Test a rider quote and booking after enabling the service area and at least one priced service.
- Test driver approval with the required approved documents and verified vehicle.
- Confirm the admin account has an existing \`admin\` or \`super_admin\` role.
- Verify all admin reads and writes against the existing RLS policies and RPCs before launch.

The admin web does not use a service-role key and does not bypass the database's approval, dispatch, fare, or audit rules.