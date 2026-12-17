# Gift tracker

A shared gift list for holidays, birthdays and other occasions. A household signs in, adds people and
occasions, and tracks each gift from idea to wrapped.

## How it is put together

- `index.html` is the whole app: markup, styles and script, no build step.
- `config.js` holds the Supabase project URL and anon key. Both are public values.
- `supabase/schema.sql` creates the tables, row level security rules and helper functions.

Data lives in Supabase. Each household's documents sit in `public.docs`, and row level security limits
every read and write to members of that household. Gifts for a person someone has chosen to hide are
stored in that member's private collection, which no other member can read.

## Setting up a new deployment

1. Create a Supabase project and run `supabase/schema.sql` in its SQL editor.
2. Put the project URL and anon key in `config.js`.
3. In Supabase, under Authentication, URL Configuration, set the Site URL to the address the app is
   served from, and add the same address to the redirect URLs.
4. Serve the repository root as a static site (for example GitHub Pages).

## Signing in and sharing

People sign in with a link sent to their email. The first person creates a household. To add someone,
invite their email address in Setup; they join the household the first time they sign in with that address.
