// Register the URL filter before loading Vercel on a public marketing page.
(() => {
  const link = document.querySelector('link[rel="canonical"]')
  if (!link) return
  const page = new URL(link.href)
  const matchesPage = url => url.origin === page.origin && (
    url.pathname === page.pathname ||
    (page.pathname !== '/' && url.pathname === page.pathname + '/')
  )
  if (!matchesPage(location)) return

  window.va = window.va || function () { (window.vaq = window.vaq || []).push(arguments) }
  window.va('beforeSend', event => {
    if (event.type !== 'pageview' && event.type !== 'event') return null
    if (!matchesPage(new URL(event.url, location.origin))) return null
    return { type: event.type, url: page.origin + page.pathname }
  })

  const script = document.createElement('script')
  script.src = '/_vercel/insights/script.js'
  script.referrerPolicy = 'no-referrer'
  document.head.append(script)

  document.addEventListener('click', event => {
    const badge = event.target.closest('a[data-aso-cta][href^="https://apps.apple.com/"]')
    if (!badge) return
    window.va('event', {
      name: 'appstore_click',
      data: { placement: badge.dataset.asoCta, page: page.pathname }
    })
  }, { capture: true, passive: true })
})()
