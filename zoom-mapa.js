function controlarZoomMapa(moldura){
 const mapa=moldura.querySelector('svg');
 let largura=0,altura=0,escala=1,gesto=null;
 function aplicarEscala(){
  mapa.style.width=Math.round(largura*escala)+'px';
  mapa.style.height=Math.round(altura*escala)+'px';
  moldura.classList.toggle('mapa-ampliado',escala>1);
 }
 function pontoNoMapa(x,y){
  const r=mapa.getBoundingClientRect();
  return {x:(x-r.left)/r.width,y:(y-r.top)/r.height};
 }
 function ampliar(novaEscala,ponto,x,y){
  escala=Math.max(1,Math.min(4,novaEscala));
  aplicarEscala();
  const r=mapa.getBoundingClientRect();
  moldura.scrollLeft+=r.left+ponto.x*r.width-x;
  moldura.scrollTop+=r.top+ponto.y*r.height-y;
 }
 function medirToques(e){
  const toques=Array.from(e.touches).filter(t=>moldura.contains(t.target));
  if(toques.length!==2)return null;
  const [a,b]=toques;
  return {x:(a.clientX+b.clientX)/2,y:(a.clientY+b.clientY)/2,
    distancia:Math.hypot(a.clientX-b.clientX,a.clientY-b.clientY)};
 }
 moldura.addEventListener('touchstart',e=>{
  const toque=medirToques(e);
  if(!toque?.distancia||!largura)return;
  if(e.cancelable)e.preventDefault();
  gesto={distancia:toque.distancia,escala,ponto:pontoNoMapa(toque.x,toque.y)};
 },{passive:false});
 moldura.addEventListener('touchmove',e=>{
  if(!gesto)return;
  const toque=medirToques(e);
  if(!toque)return;
  if(e.cancelable)e.preventDefault();
  ampliar(gesto.escala*toque.distancia/gesto.distancia,gesto.ponto,toque.x,toque.y);
 },{passive:false});
 const encerrar=()=>{gesto=null};
 moldura.addEventListener('touchend',encerrar);
 moldura.addEventListener('touchcancel',encerrar);
 // O Safari também pode tratar a pinça como um gesto de zoom da página.
 for(const evento of ['gesturestart','gesturechange']){
  moldura.addEventListener(evento,e=>e.preventDefault(),{passive:false});
 }
 return {
  ajustar(novaLargura,novaAltura){
   largura=novaLargura;altura=novaAltura;
   moldura.style.height=Math.round(altura)+'px';
   aplicarEscala();
  },
  aplicarFator(fator){
   const r=moldura.getBoundingClientRect(),x=r.left+moldura.clientWidth/2,y=r.top+moldura.clientHeight/2;
   ampliar(escala*fator,pontoNoMapa(x,y),x,y);
  }
 };
}
