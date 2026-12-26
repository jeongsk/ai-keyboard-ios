// 홈페이지 방문 통계(Google Analytics 4). 앱과는 관계없다. 측정 ID는 여기서만 고친다.
(() => {
  const id = 'G-1H2NMEG5V0';
  // 로컬에서 열어 본 것은 세지 않는다.
  if (location.hostname !== 'jeongsk.github.io') return;
  window.dataLayer = window.dataLayer || [];
  function gtag() { dataLayer.push(arguments); }
  gtag('consent', 'default', { ad_storage: 'denied', ad_user_data: 'denied', ad_personalization: 'denied' });
  gtag('js', new Date());
  gtag('config', id, { allow_google_signals: false, allow_ad_personalization_signals: false });
  const script = document.createElement('script');
  script.async = true;
  script.src = 'https://www.googletagmanager.com/gtag/js?id=' + id;
  document.head.append(script);
})();
