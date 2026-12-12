/* Botão de tema claro/escuro. A escolha fica salva neste aparelho.
   Sem escolha salva, o app segue o tema do sistema. */
(function(){
  var CHAVE='levitti-tema', raiz=document.documentElement, sistema=matchMedia('(prefers-color-scheme: dark)'), botao;
  var SOL='<svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/></svg>';
  var LUA='<svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round" aria-hidden="true"><path d="M20 14.5A8 8 0 0 1 9.5 4a8 8 0 1 0 10.5 10.5z"/></svg>';
  function salvo(){try{var t=localStorage.getItem(CHAVE);return t==='light'||t==='dark'?t:null}catch(e){return null}}
  function atual(){return raiz.dataset.theme||(sistema.matches?'dark':'light')}
  function pintar(){
    var escuro=atual()==='dark', m=document.querySelector('meta[name="theme-color"]');
    if(m)m.content=escuro?'#0a1424':'#071b6f';
    if(!botao)return;
    botao.innerHTML=escuro?SOL:LUA;
    var rotulo=escuro?'Mudar para o modo claro':'Mudar para o modo escuro';
    botao.title=rotulo;botao.setAttribute('aria-label',rotulo);
  }
  function aplicar(t){if(t)raiz.dataset.theme=t;else delete raiz.dataset.theme;pintar()}
  aplicar(salvo());
  /* mantém o quadro de Estoque (iframe) e outras abas no mesmo tema */
  addEventListener('storage',function(e){if(e.key===CHAVE)aplicar(salvo())});
  sistema.addEventListener('change',pintar);
  document.addEventListener('DOMContentLoaded',function(){
    if(window.top!==window||raiz.classList.contains('embed'))return;
    botao=document.createElement('button');
    botao.type='button';botao.id='btnTema';
    botao.style.cssText='position:absolute;z-index:15;top:calc(12px + env(safe-area-inset-top));right:14px;width:44px;height:44px;min-height:44px;padding:0;display:flex;align-items:center;justify-content:center;border-radius:50%;border:1.5px solid light-dark(#d5e0e8,#33507a);background:light-dark(#ffffff,#16233b);color:light-dark(#071b6f,#ffd54a);box-shadow:0 4px 14px rgb(0 0 0/.25);cursor:pointer';
    botao.addEventListener('click',function(){
      var novo=atual()==='dark'?'light':'dark';
      try{localStorage.setItem(CHAVE,novo)}catch(e){}
      aplicar(novo);
    });
    document.body.appendChild(botao);
    pintar();
  });
})();
