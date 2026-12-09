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

## Free hosting with Cloudflare Pages

GitHub Pages is not used for this operations portal. SLIDE is a business service, so host the admin portal on Cloudflare Pages instead and keep the existing GitHub Pages root site unchanged.

1. Create a free Cloudflare account at [Cloudflare](https://dash.cloudflare.com/sign-up). Free account creation uses an email and password; do not select a paid plan.
2. In Cloudflare, open **Workers & Pages → Create → Pages → Connect to Git**.
3. Authorize GitHub and select `mobp255-hue/SLIDER03`.
4. Select production branch `build/slide-platform`.
5. Set the project root directory to `admin-web`.
6. Set the build command to `npm run build` and the output directory to `dist`.
7. Set the Node.js version to 22 and add these build environment variables:
   - `VITE_BASE_PATH=/`
   - `VITE_SUPABASE_URL`
   - `VITE_SUPABASE_ANON_KEY`
8. Deploy. Cloudflare will publish the dashboard at the free `*.pages.dev` address and automatically rebuild it when you push to the selected branch.

The Supabase anon/publishable key is intended for browser use; RLS and audited RPCs protect the data. Never add a service-role key. Keep the Cloudflare project on the Free plan and do not enable paid add-ons. Cloudflare Pages Free currently allows 500 builds per month, one concurrent build, up to 20,000 files per site and 25 MiB per file. Static asset requests are free. Check current limits before launch.

## Important launch checks

- Confirm the production Supabase project has the repository migrations and Beitbridge seed data applied.
- Confirm the initial launch area is Beitbridge and only passenger ride services are enabled.
- Test a rider quote and booking after enabling the service area and at least one priced service.
- Test driver approval with the required approved documents and verified vehicle.
- Confirm the admin account has an existing \`admin\` or \`super_admin\` role.
- Verify all admin reads and writes against the existing RLS policies and RPCs before launch.

The admin web does not use a service-role key and does not bypass the database's approval, dispatch, fare, or audit rules.