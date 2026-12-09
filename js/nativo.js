// Integração com o app Android (Capacitor). No navegador, nada aqui é executado.

export const ehAppAndroid = () => !!window.Capacitor?.isNativePlatform?.();

export function iniciarNativo() {
  if (!ehAppAndroid()) return;
  document.documentElement.classList.add("nativo");
  const { App, StatusBar, SplashScreen } = window.Capacitor.Plugins || {};

  StatusBar?.setBackgroundColor?.({ color: "#1f3a5f" }).catch?.(() => {});
  StatusBar?.setStyle?.({ style: "DARK" }).catch?.(() => {});
  SplashScreen?.hide?.().catch?.(() => {});

  // Botão voltar do Android: fecha a janela aberta, volta uma tela ou sai do app
  App?.addListener?.("backButton", () => {
    const modal = [...document.querySelectorAll(".modal-fundo, .os-fundo")].pop();
    if (modal) { modal.remove(); return; }
    const h = location.hash;
    if (!h || h === "#/inicio" || h === "#/entrar") App.exitApp();
    else history.back();
  });

  // Ao voltar para o app depois de um tempo, recarrega a tela para pegar dados novos
  let saiuEm = 0;
  App?.addListener?.("appStateChange", ({ isActive }) => {
    if (!isActive) saiuEm = Date.now();
    else if (saiuEm && Date.now() - saiuEm > 60_000) window.dispatchEvent(new HashChangeEvent("hashchange"));
  });
}
