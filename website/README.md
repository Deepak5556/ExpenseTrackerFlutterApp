# Expense Tracker Public Website (`website/`)

Static Homepage and Privacy Policy website for **Expense Tracker (Kanakupillai)**, configured for automatic GitHub Pages deployment via GitHub Actions and Google Cloud OAuth Branding preparation.

## Structure

```text
website/
├── index.html          # Public application homepage
├── privacy.html        # Public Privacy Policy page
├── css/
│   └── style.css       # Responsive Ember-themed styling
├── js/
│   └── config.js       # Centralized placeholder configuration & UI interactions
├── assets/
│   └── logo.png        # App logo copied from assets/logo/AppLogo.png
└── README.md           # Deployment, custom domain, Search Console, and OAuth guide
```

Workflow file: `.github/workflows/deploy-website.yml`

---

## 1. Replace Configuration Placeholders

Open `website/js/config.js` and update your domain and live policy URL in one place:

- `SUPPORT_EMAIL`: Configured as `dkcreativesupport@gmail.com` (also update HTML `mailto:` fallbacks if changed later).
- `WEBSITE_DOMAIN`: Your deployed domain or GitHub Pages host (for example `deepak5556.github.io/ExpenseTrackerFlutterApp` or `yourdomain.com`).
- `PRIVACY_POLICY_URL`: Your live HTTPS Privacy Policy URL (for example `https://deepak5556.github.io/ExpenseTrackerFlutterApp/privacy.html` or `https://yourdomain.com/privacy.html`).

> Tip: For crawlers and no-JS browsers, also replace `WEBSITE_DOMAIN` and `PRIVACY_POLICY_URL` directly inside `website/index.html` and `website/privacy.html`.

---

## 2. GitHub Pages Setup & Required Repository Settings

GitHub Actions is already configured in `.github/workflows/deploy-website.yml` to deploy **only** the `website/` folder on pushes to `main`.

Complete these one-time repository settings on GitHub (`Deepak5556/ExpenseTrackerFlutterApp`):

1. Open your repository on GitHub and go to **Settings → Pages**.
2. Under **Build and deployment → Source**, select **GitHub Actions** (do *not* select "Deploy from a branch").
3. Ensure **Settings → Actions → General → Workflow permissions** allows reading repository contents (the workflow requests `contents: read`, `pages: write`, and `id-token: write`).
4. Ensure repository visibility / environment rules allow deployments to the `github-pages` environment (**Settings → Environments → github-pages**).

Once enabled, push the workflow and website files to `main` (or run the workflow manually):

- **Expected Homepage URL**: `https://deepak5556.github.io/ExpenseTrackerFlutterApp/`
- **Expected Privacy Policy URL**: `https://deepak5556.github.io/ExpenseTrackerFlutterApp/privacy.html`

*(Because all asset, CSS, JS, and navigation links in `website/` are relative without leading `/`, they work both under the `/ExpenseTrackerFlutterApp/` repository subpath and at the root `/` of a custom domain.)*

---

## 3. GitHub Actions Deployment & Checking Status

The workflow `.github/workflows/deploy-website.yml` (`Deploy Expense Tracker Website`) triggers automatically whenever files in `website/` or `.github/workflows/deploy-website.yml` are pushed to `main`, and can also be run manually via `workflow_dispatch`.

To check deployment status:

1. Open the **Actions** tab in your GitHub repository.
2. Select the **Deploy Expense Tracker Website** workflow and open the latest run.
3. Wait for the **deploy** job (`Checkout repository` → `Configure GitHub Pages` → `Upload website` → `Deploy website`) to show a green check mark.
4. Click the deployed URL shown beneath the `deploy` job (or in **Settings → Pages**) and open both `/` and `/privacy.html` in a browser.

---

## 4. How to Update the Website

1. Edit any file inside `website/` (for example `website/index.html`, `website/privacy.html`, `website/css/style.css`, or `website/js/config.js`).
2. Verify links and preview locally if desired.
3. Stage, commit, and push only your changes to `main`:
   ```bash
   git add website/ .github/workflows/deploy-website.yml
   git commit -m "Update website"
   git push origin main
   ```
4. GitHub Actions will automatically redeploy only the `website/` directory within ~30–60 seconds. You can also trigger a manual redeploy under **Actions → Deploy Expense Tracker Website → Run workflow**.

---

## 5. Connect a Custom Domain (Optional)

1. In your DNS provider, configure DNS records for your domain:
   - **Apex domain (`example.com`)**: Add `A` records pointing to GitHub Pages IPv4 addresses (`185.199.108.153`, `185.199.109.153`, `185.199.110.153`, `185.199.111.153`).
   - **Subdomain (`www.example.com` or `app.example.com`)**: Add a `CNAME` record pointing to `deepak5556.github.io`.
2. In your GitHub repository, open **Settings → Pages → Custom domain**, enter your domain, and click **Save**.
3. Create a `CNAME` file at `website/CNAME` containing only your custom domain name (e.g. `example.com`) and push to `main` so GitHub Actions deployments preserve your custom domain.
4. Once DNS propagates and TLS certificate provisioning completes, enable **Enforce HTTPS**.

---

## 6. Verify Domain Ownership in Google Search Console

Google Cloud OAuth branding requires authorized domains to be verified in **Google Search Console** under a Google account linked to your Cloud project:

1. Open [Google Search Console](https://search.google.com/search-console/) and click **Add property**.
2. Choose **Domain** (recommended when using a custom domain) or **URL prefix** (e.g., `https://deepak5556.github.io/ExpenseTrackerFlutterApp/` or `https://your-domain.com/`).
3. Complete ownership verification:
   - **Custom domain**: Add the Google Search Console `TXT` verification record in your DNS settings and click **Verify**.
   - **GitHub Pages URL prefix**: Copy the HTML verification `<meta name="google-site-verification" content="..." />` tag provided by Search Console into `<head>` of `website/index.html` (or place the verification HTML file inside `website/`), push to `main`, wait for deployment, and click **Verify**.

---

## 7. Google Cloud OAuth Branding Configuration

In **Google Cloud Console → APIs & Services → OAuth consent screen / Branding**:

1. **Application name**: `Expense Tracker` (or `Kanakupillai`).
2. **User support email**: `dkcreativesupport@gmail.com`.
3. **App logo**: Upload `website/assets/logo.png` (matching your Android launcher icon).
4. **Application home page**: Your live HTTPS homepage URL.
5. **Application privacy policy link**: Your live HTTPS Privacy Policy URL (`/privacy.html`).
6. **Authorized domains**: Add your custom domain (or verified host).
7. **Scopes**: Keep minimal scopes (`.../auth/drive.file`, basic profile/email).

> Note: Creating and hosting these pages prepares your public website and policy links for Google OAuth branding, but moving the OAuth consent screen to production still requires completing Google’s OAuth verification review.
