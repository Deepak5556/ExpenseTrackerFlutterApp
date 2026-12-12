# Expense Tracker Public Website (`website/`)

Static Homepage and Privacy Policy website for **Expense Tracker (Kanakupillai)**, designed for GitHub Pages hosting and Google Cloud OAuth Branding preparation.

## Structure

```text
website/
├── index.html          # Public application homepage
├── privacy.html        # Public Privacy Policy page
├── css/
│   └── style.css       # Responsive Ember-themed styling
├── js/
│   └── config.js       # Centralized placeholder configuration + mobile nav toggle
├── assets/
│   └── logo.png        # App logo copied from assets/logo/AppLogo.png
└── README.md           # Deployment, custom domain, Search Console, and OAuth guide
```

---

## 1. Replace Configuration Placeholders Before Publishing

Open `website/js/config.js` and update your domain and live policy URL in one place:

- `SUPPORT_EMAIL`: Configured as `dkcreativesupport@gmail.com` (also update HTML `mailto:` fallbacks if changed later).
- `WEBSITE_DOMAIN`: Your deployed domain or GitHub Pages host (for example `username.github.io/ExpenseTrackerFlutterApp` or `kanakupillai.example.com`).
- `PRIVACY_POLICY_URL`: Your live HTTPS Privacy Policy URL (for example `https://username.github.io/ExpenseTrackerFlutterApp/privacy.html` or `https://kanakupillai.example.com/privacy.html`).

> Tip: For browsers with JavaScript disabled or crawlers reading raw HTML, also replace `WEBSITE_DOMAIN` and `PRIVACY_POLICY_URL` directly inside `website/index.html` and `website/privacy.html`.

---

## 2. Deploy to GitHub Pages

Because this website lives inside `website/` (rather than the repository root `/`), the cleanest ways to publish it on GitHub Pages are:

### Option A: GitHub Actions (Recommended — deploys `website/` directly)

1. Push the repository to GitHub.
2. Open your repository on GitHub and go to **Settings → Pages**.
3. Under **Build and deployment → Source**, select **GitHub Actions**.
4. Add a workflow file at `.github/workflows/deploy-pages.yml` when ready to deploy:

```yaml
name: Deploy Website to GitHub Pages

on:
  push:
    branches: ["main"]
    paths:
      - "website/**"
  workflow_dispatch:

permissions:
  contents: read
  pages: write
  id-token: write

concurrency:
  group: "pages"
  cancel-in-progress: true

jobs:
  deploy:
    environment:
      name: github-pages
      url: ${{ steps.deployment.outputs.page_url }}
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/configure-pages@v5
      - uses: actions/upload-pages-artifact@v3
        with:
          path: "website"
      - id: deployment
        uses: actions/deploy-pages@v4
```

5. Once deployed, your URLs will be:
   - **Homepage**: `https://<github-username>.github.io/<repository-name>/`
   - **Privacy Policy**: `https://<github-username>.github.io/<repository-name>/privacy.html`

*(If deployed to a `<github-username>.github.io` user/organization site or custom domain, the URLs simplify to `/` and `/privacy.html`.)*

### Option B: Separate `gh-pages` branch

Push only the contents of `website/` to a `gh-pages` branch (`git subtree push --prefix website origin gh-pages`), then in **Settings → Pages**, set **Source** to **Deploy from a branch** → `gh-pages` / `(root)`.

---

## 3. Connect a Custom Domain (Optional)

1. In your DNS provider, configure records pointing to GitHub Pages:
   - For an apex domain (`example.com`): add `A` records pointing to GitHub Pages' IPv4 addresses (`185.199.108.153`, `185.199.109.153`, `185.199.110.153`, `185.199.111.153`).
   - For a `www` or subdomain (`app.example.com`): add a `CNAME` record pointing to `<github-username>.github.io`.
2. In your GitHub repository, open **Settings → Pages → Custom domain**, enter your domain, and click **Save**.
3. Add a `CNAME` file inside `website/` containing your custom domain name (one line, e.g. `example.com`) so GitHub Actions deployments preserve the custom domain setting.
4. Once DNS propagates and certificate issuance finishes, enable **Enforce HTTPS**.

---

## 4. Verify Domain Ownership in Google Search Console

Google Cloud OAuth branding requires authorized domains to be verified in **Google Search Console** under a Google account linked to your Cloud project:

1. Open [Google Search Console](https://search.google.com/search-console/) and click **Add property**.
2. Choose **Domain** (recommended if you own a custom domain) or **URL prefix** (e.g., `https://<github-username>.github.io/<repository-name>/` or `https://your-domain.com/`).
3. Complete verification:
   - **Custom domain**: Add the Google Search Console `TXT` verification record in your DNS registrar and click **Verify**.
   - **GitHub Pages URL prefix**: Copy the HTML verification `<meta name="google-site-verification" content="..." />` tag provided by Search Console into `<head>` of `website/index.html` (or upload the verification HTML file into `website/`), redeploy, and click **Verify**.

---

## 5. Google Cloud OAuth Branding Configuration

In **Google Cloud Console → APIs & Services → OAuth consent screen / Branding**:

1. **Application name**: `Expense Tracker` (or `Kanakupillai`).
2. **User support email**: Match the `SUPPORT_EMAIL` published on your website.
3. **App logo**: Upload `website/assets/logo.png` (matching your Play Store / Android icon).
4. **Application home page**: Your live HTTPS homepage URL (`/`).
5. **Application privacy policy link**: Your live HTTPS Privacy Policy URL (`/privacy.html`).
6. **Authorized domains**: Add your custom domain (or verified host).
7. **Scopes**: Keep minimal scopes (`.../auth/drive.file`, basic profile/email).

> Note: Creating and hosting these pages prepares your public website and policy links for Google OAuth branding, but publishing the OAuth consent screen to production still requires submitting your Google Cloud OAuth verification request and completing Google's review process.
