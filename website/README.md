# Kanakupillai Public Website (`website/`)

Static product website, Privacy Policy, Terms & Conditions, and Personal Finance Guides for **Kanakupillai – Smart Expense & Income Tracker** (`https://kanakupillai.online/`), configured for GitHub Pages deployment via `.github/workflows/deploy-website.yml`.

## Structure

```text
website/
├── index.html                                      # SEO/GEO/AEO optimized landing page
├── privacy.html                                    # Code-verified Privacy Policy & Data Safety page
├── terms.html                                      # Terms and Conditions page
├── 404.html                                        # Branded GitHub Pages 404 fallback
├── site.webmanifest                                # Web app manifest & icons
├── robots.txt                                      # Crawler directives & Sitemap pointer
├── sitemap.xml                                     # Canonical URL sitemap (9 pages)
├── app-ads.txt                                     # AdMob publisher verification
├── css/
│   └── style.css                                   # Responsive Ember SaaS stylesheet
├── js/
│   └── config.js                                   # Centralized site settings & progressive UI JS
├── guides/
│   ├── index.html                                  # Personal Finance Guides hub
│   ├── how-to-track-daily-expenses.html
│   ├── why-tracking-income-and-expenses-matters.html
│   ├── organize-personal-finances-google-sheets.html
│   ├── how-to-maintain-monthly-expense-journal.html
│   └── expense-tracking-vs-budget-management.html
└── assets/
    ├── logo.png                                    # 512x512 app icon
    ├── logo-96.png / logo-96.webp                  # Lightweight nav/footer icon
    ├── og-image.png / og-image.webp                # 1200x630 Open Graph social card
    └── screens/                                    # Genuine captured Flutter UI screenshots (WebP + PNG)
```

---

## 1. Automated GitHub Pages Deployment

The workflow `.github/workflows/deploy-website.yml` automatically deploys `website/` whenever files in `website/` or the workflow are pushed to `main`.

To deploy updates:

```bash
git add website/
git commit -m "Update Kanakupillai website SEO and content"
git push origin main
```

---

## 2. Google Search Console Setup (`https://search.google.com/search-console`)

1. Sign in to Google Search Console and verify ownership of `kanakupillai.online` (Domain property via DNS `TXT` record recommended, or URL prefix `https://kanakupillai.online/`).
2. Open **Sitemaps** and submit `sitemap.xml` (`https://kanakupillai.online/sitemap.xml`).
3. Use **URL Inspection** to check `/` (`index.html`), `/privacy.html`, `/terms.html`, and `/guides/` and click **Request Indexing** after deploying major updates.
4. Monitor **Page Indexing**, **Core Web Vitals**, **HTTPS**, and **Enhancements** for structured data feedback.

---

## 3. Validation Tools

- **Google PageSpeed Insights:** `https://pagespeed.web.dev/`
- **Google Rich Results Test:** `https://search.google.com/test/rich-results`
- **Schema Markup Validator:** `https://validator.schema.org/`
- **Facebook Sharing Debugger:** `https://developers.facebook.com/tools/debug/`
