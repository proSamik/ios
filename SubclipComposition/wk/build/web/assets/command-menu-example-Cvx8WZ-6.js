import{y as o}from"./index-C7W26WUu.js";import{c as R}from"./snapcn-remotion-Bpg4y98l.js";import"./index-BaFpIp0v.js";import{u as b}from"./theme-BrbYWkz1.js";import{r as k,a as T,b as E}from"./timeline-9-3E3dgK.js";import{l as F}from"./Geist-D1Z_Av5I.js";import{m as h}from"./color-eOwqtwK9.js";import{e as w}from"./motion-DgZd-SWg.js";import"./ABeeZee-zf0hehwd-DQCfDa4J.js";F("normal",{weights:["400","500","600","700","800"],subsets:["latin"],ignoreTooManyRequestsWarning:!0});function j(e){return{idleBg:e.popover,hoverBg:e.accent,pressBg:h(e.accent,e.foreground,.08),selectedBg:e.accent,idleFg:e.popoverForeground,selectedFg:e.accentForeground,idleIcon:e.mutedForeground,selectedIcon:e.foreground,kbdBg:e.muted,kbdFg:e.mutedForeground,kbdBorder:e.border}}function x(e,n){switch(e){case"hover":return{background:n.hoverBg,labelColor:n.idleFg,iconColor:n.selectedIcon,scale:1};case"press":return{background:n.pressBg,labelColor:n.idleFg,iconColor:n.selectedIcon,scale:.98};case"selected":return{background:n.selectedBg,labelColor:n.selectedFg,iconColor:n.selectedIcon,scale:1};default:return{background:n.idleBg,labelColor:n.idleFg,iconColor:n.idleIcon,scale:1}}}const P={search:"M11 4a7 7 0 1 0 0 14 7 7 0 0 0 0-14ZM20 20l-3.5-3.5",settings:"M12 9a3 3 0 1 0 0 6 3 3 0 0 0 0-6ZM12 2v3 M12 19v3 M4.2 4.2l2.1 2.1 M17.7 17.7l2.1 2.1 M2 12h3 M19 12h3 M4.2 19.8l2.1-2.1 M17.7 6.3l2.1-2.1",user:"M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8ZM5 20a7 7 0 0 1 14 0",file:"M7 3h7l4 4v14H7ZM14 3v4h4"};function Y({icon:e,color:n}){return o.jsx("svg",{width:16,height:16,viewBox:"0 0 24 24",fill:"none",children:o.jsx("path",{d:P[e],stroke:n,strokeWidth:"2",strokeLinecap:"round",strokeLinejoin:"round"})})}function A({style:e,state:n="idle",ctx:t,label:r,icon:a,shortcut:d,width:c,radius:l}){const i=e??x(n,t);return o.jsxs("div",{style:{width:c,boxSizing:"border-box",display:"flex",alignItems:"center",justifyContent:"space-between",gap:12,padding:"8px 12px",borderRadius:l,transform:`scale(${i.scale})`,background:i.background,color:i.labelColor,fontSize:14,letterSpacing:"-0.01em"},children:[o.jsxs("span",{style:{display:"flex",alignItems:"center",gap:10,minWidth:0},children:[a!==void 0&&o.jsx("span",{style:{display:"flex",flexShrink:0},children:o.jsx(Y,{icon:a,color:i.iconColor})}),o.jsx("span",{style:{overflow:"hidden",textOverflow:"ellipsis",whiteSpace:"nowrap"},children:r})]}),d!==void 0&&o.jsx("kbd",{style:{flexShrink:0,display:"inline-flex",alignItems:"center",gap:2,height:20,padding:"0 6px",fontSize:12,fontFamily:"inherit",letterSpacing:"0.05em",color:t.kbdFg,background:t.kbdBg,border:`1px solid ${t.kbdBorder}`,borderRadius:Math.max(4,l-4)},children:d})]})}F("normal",{weights:["400","500","600","700","800"],subsets:["latin"],ignoreTooManyRequestsWarning:!0});const I=440,_=I-16,L=.5;function D(e,n,t){const r=(t===void 0?n:k(n,t)).trim().toLowerCase();return r===""?e:e.filter(a=>a.label.toLowerCase().includes(r))}function O(e){return{panelBg:e.popover,panelBorder:e.border,inputFg:e.popoverForeground,placeholderFg:e.mutedForeground,mutedFg:e.mutedForeground,divider:e.border,caret:e.foreground,radius:e.radius,itemCtx:j(e)}}function y(e,n){return e==="opened"?{backdropOpacity:1,panelOpacity:1,panelScale:1,panelTranslateY:0}:{backdropOpacity:0,panelOpacity:0,panelScale:.96,panelTranslateY:8}}function $(e,n,t,r){return e===r?"press":e===n?"selected":e===t?"hover":"idle"}function N({state:e="closed",style:n,query:t="",revealCount:r,items:a=[{icon:"user",label:"Profile",shortcut:"⌘ P"},{icon:"settings",label:"Settings",shortcut:"⌘ S"},{icon:"file",label:"New File",shortcut:"⌘ N"},{icon:"search",label:"Search docs"}],selectedIndex:d=-1,highlightedIndex:c=-1,pressedIndex:l=-1,itemStyles:i,theme:u,className:p}){const m=b(u,"light"),s=O(m),g=n??y(e),v=r===void 0?t:k(t,r),S=D(a,t,r);return o.jsxs("div",{style:{position:"absolute",inset:0,display:"flex",alignItems:"flex-start",justifyContent:"center",paddingTop:"18%",fontFamily:"Geist, -apple-system, BlinkMacSystemFont, sans-serif"},children:[o.jsx("div",{style:{position:"absolute",inset:0,background:`rgba(0, 0, 0, ${L*g.backdropOpacity})`}}),o.jsxs("div",{className:p,style:{position:"relative",width:I,boxSizing:"border-box",transformOrigin:"top",transform:`translateY(${g.panelTranslateY}px) scale(${g.panelScale})`,opacity:g.panelOpacity,background:s.panelBg,border:`1px solid ${s.panelBorder}`,borderRadius:s.radius+6,padding:8,display:"flex",flexDirection:"column",boxShadow:"0 24px 48px -12px rgba(0,0,0,0.25)"},children:[o.jsxs("div",{style:{display:"flex",alignItems:"center",gap:10,padding:"8px 10px"},children:[o.jsx("svg",{width:18,height:18,viewBox:"0 0 24 24",fill:"none",children:o.jsx("path",{d:"M11 4a7 7 0 1 0 0 14 7 7 0 0 0 0-14ZM20 20l-3.5-3.5",stroke:s.mutedFg,strokeWidth:"2",strokeLinecap:"round",strokeLinejoin:"round"})}),o.jsxs("span",{style:{display:"flex",alignItems:"center",fontSize:15,letterSpacing:"-0.01em",color:v?s.inputFg:s.placeholderFg},children:[v||"Type a command or search…",o.jsx("span",{style:{display:"inline-block",width:1.5,height:18,marginLeft:1,background:s.caret}})]})]}),o.jsx("div",{style:{height:1,background:s.divider,margin:"4px 0"}}),o.jsx("div",{style:{display:"flex",flexDirection:"column",gap:2,padding:"4px 0"},children:S.length===0?o.jsx("div",{style:{padding:"20px 12px",textAlign:"center",fontSize:14,color:s.mutedFg},children:"No results found."}):S.map((f,C)=>{const B=i?.[C];return o.jsx(A,{style:B??x($(C,d,c,l),s.itemCtx),ctx:s.itemCtx,label:f.label,icon:f.icon,shortcut:f.shortcut,width:_,radius:m.radius},f.label)})})]})]})}const U=12;function z(e,n,t){return{backdropOpacity:e.backdropOpacity+(n.backdropOpacity-e.backdropOpacity)*t,panelOpacity:e.panelOpacity+(n.panelOpacity-e.panelOpacity)*t,panelScale:e.panelScale+(n.panelScale-e.panelScale)*t,panelTranslateY:e.panelTranslateY+(n.panelTranslateY-e.panelTranslateY)*t}}function W(e,n={}){const{theme:t,mode:r,speed:a=1,defaultDuration:d=U}=n,c=b(t,r);O(c);const{from:l,to:i,progress:u}=T(e,"closed",a,d),p=w.out(u);return z(y(l),y(i),p)}const Q=8;function H(e,n,t){return{background:h(e.background,n.background,t),labelColor:h(e.labelColor,n.labelColor,t),iconColor:h(e.iconColor,n.iconColor,t),scale:e.scale+(n.scale-e.scale)*t}}function Z(e,n={}){const{theme:t,mode:r,speed:a=1,defaultDuration:d=Q}=n,c=b(t,r),l=j(c),{from:i,to:u,progress:p}=T(e,"idle",a,d),m=w.out(p);return H(x(i,l),x(u,l),m)}const M="settings",q=20,G=30,V=4,se=[],ie=(e={})=>{const n=R(),t=W([{at:16,state:"opened",duration:16},{at:108,state:"closed",duration:12}]),r=E(Math.max(0,n-q),G,M.length,V),a=Z([{at:84,state:"hover",duration:8},{at:92,state:"press",duration:6},{at:100,state:"selected",duration:8}]);return o.jsx("div",{style:{position:"relative",width:"100%",height:"100%"},children:o.jsx(N,{style:t,query:M,revealCount:r,itemStyles:[a]})})},le=(e={})=>`import { useCurrentFrame } from "../../../snapcn/snapcn-remotion";
import { revealCount } from "../remocn-ui/core/index";
import { CommandMenu } from "../remocn-ui/command-menu/index";
import { useCommandMenuTransition } from "../remocn-ui/command-menu/use-command-menu-transition";
import { useCommandMenuItemTransition } from "../remocn-ui/command-menu-item/use-command-menu-item-transition";

const QUERY = "settings";
const TYPE_START = 20;
const FPS = 30;
const CPS = 4;

export const Scene = () => {
  const frame = useCurrentFrame();

  // Panel zooms in, holds while query is typed and a row is selected, then closes.
  const panelStyle = useCommandMenuTransition(
    [
      { at: 16, state: "opened", duration: 16 },
      { at: 108, state: "closed", duration: 12 },
    ],
  );

  // revealCount drives how many characters of QUERY are visible — the component
  // filters the list as more characters appear.
  const revealed = revealCount(
    Math.max(0, frame - TYPE_START),
    FPS,
    QUERY.length,
    CPS,
  );

  // Animate the first row of the filtered list: idle → hover → press → selected.
  const itemStyle = useCommandMenuItemTransition(
    [
      { at: 84, state: "hover",    duration: 8 },
      { at: 92, state: "press",    duration: 6 },
      { at: 100, state: "selected", duration: 8 },
    ],
  );

  return (
    <div style={{ position: "relative", width: "100%", height: "100%" }}>
      <CommandMenu
        style={panelStyle}
        query={QUERY}
        revealCount={revealed}
        itemStyles={[itemStyle]}
      />
    </div>
  );
};`;export{ie as CommandMenuExampleScene,le as commandMenuExampleCode,se as commandMenuExampleControls};
