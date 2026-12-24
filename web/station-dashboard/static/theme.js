try {
  document.documentElement.dataset.theme = localStorage.getItem('adsb-theme') || 'system';
} catch {
  /* System theme */
}
