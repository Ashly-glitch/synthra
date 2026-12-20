# Setting up Synthra

This puts Synthra online as its own website, with real accounts, saved chats, and Mac and Windows apps.
You create the accounts yourself. Never paste a password or secret key into a chat with anyone, including Claude.

**What's in this folder**

| Path | What it is |
|---|---|
| `docs/index.html` | The Synthra website and chat app |
| `docs/config.js` | Your Supabase and GitHub settings (step 2 and step 5) |
| `supabase/schema.sql` | The database and its security rules (step 1) |
| `supabase/functions/chat/index.ts` | The secure server code that talks to the AI and enforces the free limits (step 3) |
| `mac/` | The Mac app. `mac/build.sh` builds it and puts the installer in `docs/downloads/` |
| `desktop/` | The Windows app |
| `.github/workflows/build-desktop.yml` | Builds the Windows `.exe` for you on GitHub (step 6) |

**What it costs:** Supabase, GitHub and GitHub Pages are free at this size. The AI costs money per message (about $0.001 per message on the standard model). Anthropic requires a payment method, and **you must be 18 or older**, or have a parent create and own that account.

---

## 1. Supabase (accounts and database)

1. Go to **supabase.com** and sign up. Create a **New project** named `synthra`. Save the database password somewhere safe.
2. In the project, open **SQL Editor**, click **New query**, paste everything in `supabase/schema.sql`, and click **Run**.
3. Open **Authentication > Sign In / Providers > Email**. Make sure **Email** is on. Turn **Confirm email** off while it's just friends, because Supabase's free email only sends a couple of messages an hour. Before a wide launch, add your own email sender (SMTP) and turn it back on.

## 2. Connect the website to Supabase

1. In Supabase, open **Project Settings > API** (or **Data API**). Copy the **Project URL** and the **anon / public** key.
   The anon key is meant to be public. Do **not** use the `service_role` key here.
2. Open `docs/config.js` and paste them in place of `https://YOUR-PROJECT.supabase.co` and `YOUR-ANON-PUBLIC-KEY`.

## 3. The AI key and the chat function

1. Go to **console.anthropic.com**, sign up (18+ or a parent), add billing, and set a low **monthly spend limit** (for example $10) so you can't get a surprise bill.
2. Create an **API key**. Keep it secret.
3. In Supabase, open **Edge Functions**, then **Secrets**, and add a secret named `ANTHROPIC_API_KEY` with your key as the value.
4. Still in **Edge Functions**, click **Deploy a new function > Via Editor**. Name it exactly `chat`, replace the example code with everything in `supabase/functions/chat/index.ts`, and click **Deploy**.

The key lives only in Supabase. The website never sees it.

## 4. Put the website online (GitHub Pages, free)

1. Sign up at **github.com**. Create a new **public** repository named `synthra`.
2. Upload everything in this `synthra-app` folder to it (**Add file > Upload files**, then drag in the files and folders). Keep the folder structure the same.
3. Open **Settings > Pages**. Under **Build and deployment**, pick **Deploy from a branch**, branch **main**, folder **/docs**, and click **Save**.
4. After a minute your site is live at `https://YOUR-GITHUB-NAME.github.io/synthra/`.
5. Back in Supabase, open **Authentication > URL Configuration**. Set **Site URL** to that address and add it under **Redirect URLs** too. This makes the confirm-email and reset-password links come back to your site.

Now try it: open your site, click **Sign up**, fill in the form, and chat.

**Make yourself unlimited:** in Supabase **SQL Editor**, run this line with your own email:

```sql
update public.profiles set plan = 'owner' where email = 'you@example.com';
```

## 5. Point the downloads at your GitHub

1. In `docs/config.js`, set `GITHUB_REPO` to `YOUR-GITHUB-NAME/synthra`.
2. In `desktop/app-url.json`, set `url` to your website address followed by `#chat`, for example `https://YOUR-GITHUB-NAME.github.io/synthra/#chat`.
3. Upload both changed files to GitHub again.

## 6. The Mac and Windows apps

**Mac:** nothing to do. The installer is already in `docs/downloads/`, so **Launch Synthra** works as soon as the website is online. It runs on Apple silicon Macs (macOS 12 or newer) and Intel Macs (macOS 13 or newer).

**Windows:**
1. On GitHub, open your repository's **Actions** tab, and turn on workflows if it asks.
2. Click **Build desktop app**, then **Run workflow**, type a new version number, such as `1.1.1`, and run it. GitHub tests the app on Windows first, and only publishes it if every test passes.
3. When it finishes, **Releases** has `Synthra-windows.exe`, and the website's Windows button works.

The apps aren't signed by Apple or Microsoft. The first time, Mac users have to allow Synthra in **System Settings > Privacy & Security > Open Anyway**, and Windows users click **More info > Run anyway**. The install window on the website explains this. An Apple Developer account ($99 a year, 18+ or a parent) removes the Mac step.

### Synthra Code and the built-in browser

- **Photos** need one extra database step: run `supabase/photos.sql` in the Supabase SQL Editor, then deploy the new `supabase/functions/chat/index.ts`, then upload the new website, in that order.
- **Synthra Code** needs one extra database step: run `supabase/code-mode.sql` in the Supabase SQL Editor, then deploy the new `supabase/functions/chat/index.ts`. Do both before uploading the new website. Until the SQL is run, the website hides the Synthra Code button.
- **The browser** is in the Mac app (`mac/Browser.swift`, rebuild with `mac/build.sh https://YOUR-WEBSITE/#chat`) and the Windows app (`desktop/`), version 1.1.0 and newer.

## 7. Optional: your own domain

Buy a domain (about $10–15 a year at Namecheap, Cloudflare or Porkbun). Then, in GitHub **Settings > Pages > Custom domain**, follow GitHub's steps. Afterwards, update the Supabase **Site URL** and `desktop/app-url.json` to the new address.

## Later: Synthra Pro and Pro+

The plans already exist in the database (`free`, `pro`, `pro_plus`, `owner`), and the chat function already applies their limits. To charge for them you'll need a payments account (Stripe, which needs an adult as the owner). Its webhook would set `plan` to `pro` or `pro_plus` when someone pays. Until then, you can set someone's plan by hand with the same SQL line as above.

## The limits (enforced on the server, so they can't be bypassed)

| Plan | Limits |
|---|---|
| Free | 3 new chats per day, 10 messages per chat. Deleting chats or pressing New chat doesn't reset the count. |
| Pro | 100 messages per day, unlimited chats |
| Pro+ | Pro, plus 250 messages a month on the Advanced model (an "Advanced" switch appears in the chat) |
| Owner | No limits |

The standard model is `claude-haiku-5-5`. The Advanced model is `claude-opus-5-5`. To change them, add the secrets `SYNTHRA_STANDARD_MODEL` and `SYNTHRA_ADVANCED_MODEL` in Supabase.
