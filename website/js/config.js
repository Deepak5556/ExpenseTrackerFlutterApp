/**
 * Centralized public website configuration and lightweight progressive UX.
 * Preserves Google OAuth branding placeholders and interactive UI controls.
 */
(function () {
  'use strict';

  var SITE_CONFIG = {
    SUPPORT_EMAIL: 'dkcreativesupport@gmail.com',
    WEBSITE_DOMAIN: 'kanakupillai.online',
    PRIVACY_POLICY_URL: 'https://kanakupillai.online/privacy.html',
    TERMS_URL: 'https://kanakupillai.online/terms.html',
    PLAY_STORE_URL:
      'https://play.google.com/store/apps/details?id=com.app.tracker.expense_journal_budget',
    APP_VERSION: '1.0.0',
    EFFECTIVE_DATE: 'January 1, 2027',
    DEVELOPER_NAME: 'Deepak',
    DEVELOPER_URL: 'https://deepakportfolioo.web.app/'
  };

  window.EXPENSE_TRACKER_SITE_CONFIG = SITE_CONFIG;

  function applyPlaceholders() {
    var supportEmail = SITE_CONFIG.SUPPORT_EMAIL;
    var websiteDomain = SITE_CONFIG.WEBSITE_DOMAIN;
    var privacyUrl = SITE_CONFIG.PRIVACY_POLICY_URL;
    var effectiveDate = SITE_CONFIG.EFFECTIVE_DATE;

    var emailLinks = document.querySelectorAll('[data-config="support-email-link"]');
    for (var i = 0; i < emailLinks.length; i++) {
      var link = emailLinks[i];
      link.textContent = supportEmail;
      if (supportEmail && supportEmail.indexOf('@') !== -1) {
        link.setAttribute('href', 'mailto:' + supportEmail);
      }
    }

    var domainNodes = document.querySelectorAll('[data-config="website-domain"]');
    for (var j = 0; j < domainNodes.length; j++) {
      domainNodes[j].textContent = websiteDomain;
    }

    var privacyNodes = document.querySelectorAll('[data-config="privacy-policy-url"]');
    for (var k = 0; k < privacyNodes.length; k++) {
      privacyNodes[k].textContent = privacyUrl;
    }

    var dateNodes = document.querySelectorAll('[data-config="effective-date"]');
    for (var m = 0; m < dateNodes.length; m++) {
      dateNodes[m].textContent = effectiveDate;
    }
  }

  function setupMobileNav() {
    var toggle = document.querySelector('.nav-toggle');
    var navMenu = document.getElementById('primary-nav');
    var backdrop = document.querySelector('.nav-backdrop');
    if (!toggle || !navMenu) return;

    function setOpen(open) {
      toggle.setAttribute('aria-expanded', open ? 'true' : 'false');
      navMenu.classList.toggle('is-open', open);
      document.body.classList.toggle('nav-open', open);
      if (backdrop) {
        backdrop.classList.toggle('is-open', open);
      }
    }

    toggle.addEventListener('click', function () {
      var isOpen = toggle.getAttribute('aria-expanded') === 'true';
      setOpen(!isOpen);
    });

    if (backdrop) {
      backdrop.addEventListener('click', function () {
        setOpen(false);
      });
    }

    document.addEventListener('keydown', function (event) {
      if (event.key === 'Escape' && navMenu.classList.contains('is-open')) {
        setOpen(false);
        toggle.focus();
      }
    });

    window.addEventListener(
      'resize',
      function () {
        if (window.innerWidth > 900 && navMenu.classList.contains('is-open')) {
          setOpen(false);
        }
      },
      { passive: true }
    );

    var links = navMenu.querySelectorAll('a');
    for (var i = 0; i < links.length; i++) {
      links[i].addEventListener('click', function () {
        setOpen(false);
      });
    }
  }

  function setupScrollChrome() {
    var header = document.querySelector('.site-header');
    var backToTop = document.querySelector('.back-to-top');
    var ticking = false;

    function updateOnScroll() {
      var y = window.scrollY || window.pageYOffset || 0;
      if (header) {
        header.classList.toggle('is-scrolled', y > 10);
      }
      if (backToTop) {
        backToTop.classList.toggle('is-shown', y > 360);
      }
      ticking = false;
    }

    window.addEventListener(
      'scroll',
      function () {
        if (!ticking) {
          ticking = true;
          window.requestAnimationFrame(updateOnScroll);
        }
      },
      { passive: true }
    );
    updateOnScroll();

    if (backToTop) {
      backToTop.addEventListener('click', function () {
        var reduced =
          window.matchMedia &&
          window.matchMedia('(prefers-reduced-motion: reduce)').matches;
        window.scrollTo({
          top: 0,
          behavior: reduced ? 'auto' : 'smooth'
        });
      });
    }
  }

  function setupPreviewTabs() {
    var tabs = document.querySelectorAll('.preview-tab[data-tab-target]');
    if (!tabs.length) return;

    function activateTab(selectedTab) {
      var targetId = selectedTab.getAttribute('data-tab-target');
      for (var i = 0; i < tabs.length; i++) {
        var tab = tabs[i];
        var isSelected = tab === selectedTab;
        tab.setAttribute('aria-selected', isSelected ? 'true' : 'false');
        tab.setAttribute('tabindex', isSelected ? '0' : '-1');
        var panelId = tab.getAttribute('data-tab-target');
        var panel = panelId ? document.getElementById(panelId) : null;
        if (panel) {
          if (panel.id === targetId) {
            panel.removeAttribute('hidden');
          } else {
            panel.setAttribute('hidden', '');
          }
        }
      }
    }

    for (var i = 0; i < tabs.length; i++) {
      (function (index) {
        var tab = tabs[index];
        tab.addEventListener('click', function () {
          activateTab(tab);
        });
        tab.addEventListener('keydown', function (event) {
          if (event.key !== 'ArrowRight' && event.key !== 'ArrowLeft') return;
          event.preventDefault();
          var nextIdx =
            event.key === 'ArrowRight'
              ? (index + 1) % tabs.length
              : (index - 1 + tabs.length) % tabs.length;
          tabs[nextIdx].focus();
          activateTab(tabs[nextIdx]);
        });
      })(i);
    }
  }

  function setupRevealsAndScrollSpy() {
    var reducedMotion =
      window.matchMedia &&
      window.matchMedia('(prefers-reduced-motion: reduce)').matches;

    var revealEls = document.querySelectorAll('[data-reveal]');
    if (
      revealEls.length &&
      !reducedMotion &&
      'IntersectionObserver' in window
    ) {
      var revealObserver = new IntersectionObserver(
        function (entries, obs) {
          for (var i = 0; i < entries.length; i++) {
            if (entries[i].isIntersecting) {
              entries[i].target.classList.add('is-visible');
              obs.unobserve(entries[i].target);
            }
          }
        },
        { threshold: 0.08, rootMargin: '0px 0px -24px 0px' }
      );

      for (var r = 0; r < revealEls.length; r++) {
        revealEls[r].classList.add('reveal-target');
        revealObserver.observe(revealEls[r]);
      }
    }

    var tocLinks = document.querySelectorAll('.policy-toc a[href^="#"]');
    if (tocLinks.length && 'IntersectionObserver' in window) {
      var linkById = {};
      var observedSections = [];
      for (var t = 0; t < tocLinks.length; t++) {
        var href = tocLinks[t].getAttribute('href');
        if (!href) continue;
        var target = document.getElementById(href.slice(1));
        if (target) {
          linkById[target.id] = tocLinks[t];
          observedSections.push(target);
        }
      }

      if (observedSections.length) {
        var spyObserver = new IntersectionObserver(
          function (entries) {
            for (var e = 0; e < entries.length; e++) {
              if (!entries[e].isIntersecting) continue;
              for (var l = 0; l < tocLinks.length; l++) {
                tocLinks[l].classList.remove('is-active');
              }
              var activeLink = linkById[entries[e].target.id];
              if (activeLink) {
                activeLink.classList.add('is-active');
              }
            }
          },
          { rootMargin: '-20% 0px -65% 0px', threshold: 0 }
        );

        for (var s = 0; s < observedSections.length; s++) {
          spyObserver.observe(observedSections[s]);
        }
      }
    }
  }

  function init() {
    applyPlaceholders();
    setupMobileNav();
    setupScrollChrome();
    setupPreviewTabs();
    setupRevealsAndScrollSpy();
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
