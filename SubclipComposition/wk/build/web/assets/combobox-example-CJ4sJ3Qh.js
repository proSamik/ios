import{y as r}from"./index-C7W26WUu.js";import{c as O}from"./snapcn-remotion-Bpg4y98l.js";import"./index-BaFpIp0v.js";import{u as T}from"./theme-BrbYWkz1.js";import{r as w,a as I,b as P}from"./timeline-9-3E3dgK.js";import{l as $}from"./Geist-D1Z_Av5I.js";import{i as k,a as A}from"./index-BCZonnz9.js";import{S as B,s as U,a as Q,u as D}from"./use-select-item-transition-C823021O.js";import{e as W}from"./motion-DgZd-SWg.js";import"./ABeeZee-zf0hehwd-DQCfDa4J.js";import"./index-BBCIEV9p.js";import"./color-eOwqtwK9.js";$("normal",{weights:["400","500","600","700","800"],subsets:["latin"],ignoreTooManyRequestsWarning:!0});const l=280;function _(e,o,t){const n=(t===void 0?o:w(o,t)).trim().toLowerCase();return n===""?e:e.filter(i=>i.toLowerCase().includes(n))}function R(e){return{triggerCtx:k(e),panelBg:e.popover,panelBorder:e.border,mutedFg:e.mutedForeground,radius:e.radius,itemCtx:Q(e)}}function g(e,o){return e==="opened"?{panelOpacity:1,panelScale:1,panelTranslateY:0}:{panelOpacity:0,panelScale:.96,panelTranslateY:-4}}function z(e,o,t,n){return e===n?"press":e===o?"selected":e===t?"hover":"idle"}function M({state:e="closed",style:o,query:t="",revealCount:n,placeholder:i="Select a fruit…",items:c=["Apple","Banana","Orange","Grape"],selectedIndex:p=-1,highlightedIndex:d=-1,pressedIndex:u=-1,itemStyles:m,inputStyle:x,theme:Y,className:j}){const b=T(Y,"light"),a=R(b),f=o??g(e),h=n===void 0?t:w(t,n),y=_(c,t,n),s=x??A(h?"typing":"idle",a.triggerCtx),E=h.length*8;return r.jsx("div",{className:j,style:{position:"absolute",inset:0,display:"flex",alignItems:"center",justifyContent:"center",background:"transparent",fontFamily:"Geist, -apple-system, BlinkMacSystemFont, sans-serif"},children:r.jsxs("div",{style:{position:"relative",width:l},children:[r.jsxs("div",{style:{position:"relative",display:"flex",alignItems:"center",width:l,boxSizing:"border-box",height:40,padding:"0 14px",fontSize:15,letterSpacing:"-0.01em",background:s.background,border:`1px solid ${s.borderColor}`,borderRadius:b.radius,boxShadow:`0 0 0 ${s.ringWidth}px ${s.ringColor}`},children:[r.jsx("span",{style:{position:"absolute",left:14,color:a.triggerCtx.mutedForeground,opacity:s.valueReveal>0?0:s.placeholderOpacity,pointerEvents:"none",whiteSpace:"nowrap"},children:i}),r.jsxs("div",{style:{display:"flex",alignItems:"center",minWidth:0},children:[r.jsx("span",{style:{display:"inline-block",width:E*s.valueReveal,overflow:"hidden",whiteSpace:"nowrap",color:a.triggerCtx.foreground},children:h}),r.jsx("span",{style:{flexShrink:0,width:2,height:17,borderRadius:1,background:a.triggerCtx.foreground,opacity:s.caretOpacity}})]})]}),r.jsx("div",{style:{position:"absolute",top:"calc(100% + 6px)",left:0,width:l,boxSizing:"border-box",transformOrigin:"top",transform:`translateY(${f.panelTranslateY}px) scale(${f.panelScale})`,opacity:f.panelOpacity,background:a.panelBg,border:`1px solid ${a.panelBorder}`,borderRadius:a.radius,padding:4,display:"flex",flexDirection:"column",gap:2,boxShadow:"0 16px 32px -12px rgba(0,0,0,0.25)"},children:y.length===0?r.jsx("div",{style:{padding:"12px",textAlign:"center",fontSize:14,color:a.mutedFg},children:"No results found."}):y.map((S,v)=>{const F=m?.[v];return r.jsx(B,{style:F??U(z(v,p,d,u),a.itemCtx),ctx:a.itemCtx,label:S,width:l-8,radius:b.radius,check:a.itemCtx.check},S)})})]})})}const G=12;function L(e,o,t){return{panelOpacity:e.panelOpacity+(o.panelOpacity-e.panelOpacity)*t,panelScale:e.panelScale+(o.panelScale-e.panelScale)*t,panelTranslateY:e.panelTranslateY+(o.panelTranslateY-e.panelTranslateY)*t}}function N(e,o={}){const{theme:t,mode:n,speed:i=1,defaultDuration:c=G}=o,p=T(t,n);R(p);const{from:d,to:u,progress:m}=I(e,"closed",i,c),x=W.out(m);return L(g(d),g(u),x)}const C="ba",H=32,q=30,J=4,le=["placeholder"],ce=(e={})=>{const o=O(),t=N([{at:16,state:"opened",duration:12},{at:100,state:"closed",duration:12}]),n=P(Math.max(0,o-H),q,C.length,J),i=D([{at:60,state:"hover",duration:8},{at:72,state:"press",duration:6},{at:80,state:"selected",duration:8}]);return r.jsx("div",{style:{position:"relative",width:"100%",height:"100%"},children:r.jsx(M,{style:t,query:C,revealCount:n,itemStyles:[i],placeholder:e.placeholder??"Select a fruit…"})})},pe=(e={})=>{const o=e.placeholder,t=[];o!==void 0&&o!=="Select a fruit…"&&t.push(`placeholder="${o}"`);const n=t.length?`
        ${t.join(`
        `)}`:"",i="";return`import { useCurrentFrame } from "../../../snapcn/snapcn-remotion";
import { revealCount } from "../remocn-ui/core/index";
import { Combobox } from "../remocn-ui/combobox/index";
import { useComboboxTransition } from "../remocn-ui/combobox/use-combobox-transition";
import { useSelectItemTransition } from "../remocn-ui/select-item/use-select-item-transition";

// Typing "ba" filters ["Apple","Banana","Orange","Grape"] to ["Banana"].
const QUERY = "ba";
const TYPE_START = 32;
const FPS = 30;
const CPS = 4;

export const Scene = () => {
  const frame = useCurrentFrame();

  // Panel opens at frame 16, closes at frame 100.
  const panelStyle = useComboboxTransition(
    [
      { at: 16, state: "opened", duration: 12 },
      { at: 100, state: "closed", duration: 12 },
    ]${i},
  );

  // revealCount drives how many characters of QUERY are visible.
  const revealed = revealCount(
    Math.max(0, frame - TYPE_START),
    FPS,
    QUERY.length,
    CPS,
  );

  // Animate the first row of the filtered list once "ba" narrows it to Banana.
  const itemStyle = useSelectItemTransition(
    [
      { at: 60, state: "hover",    duration: 8 },
      { at: 72, state: "press",    duration: 6 },
      { at: 80, state: "selected", duration: 8 },
    ]${i},
  );

  return (
    <div style={{ position: "relative", width: "100%", height: "100%" }}>
      <Combobox${n}
        style={panelStyle}
        query={QUERY}
        revealCount={revealed}
        itemStyles={[itemStyle]}
      />
    </div>
  );
};`};export{ce as ComboboxExampleScene,pe as comboboxExampleCode,le as comboboxExampleControls};
