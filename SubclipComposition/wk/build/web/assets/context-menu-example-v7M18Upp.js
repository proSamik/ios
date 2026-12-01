import{y as n}from"./index-C7W26WUu.js";import{l as v}from"./Geist-D1Z_Av5I.js";import"./index-BaFpIp0v.js";import{u as f}from"./theme-BrbYWkz1.js";import{a as R,d as W}from"./timeline-9-3E3dgK.js";import{m as w}from"./color-eOwqtwK9.js";import"./snapcn-remotion-Bpg4y98l.js";import{e as I}from"./motion-DgZd-SWg.js";import{u as Y,C as L}from"./use-cursor-path--f93CLWx.js";import"./ABeeZee-zf0hehwd-DQCfDa4J.js";v("normal",{weights:["400","500","600","700","800"],subsets:["latin"],ignoreTooManyRequestsWarning:!0});function S(t){return{idleBg:t.popover,hoverBg:t.accent,pressBg:w(t.accent,t.foreground,.08),idleFg:t.popoverForeground}}function y(t,e){switch(t){case"hover":return{background:e.hoverBg,labelColor:e.idleFg,scale:1};case"press":return{background:e.pressBg,labelColor:e.idleFg,scale:.98};default:return{background:e.idleBg,labelColor:e.idleFg,scale:1}}}const T=240;function j({style:t,state:e="idle",label:o="Profile",width:r=T,theme:s}){const i=f(s,"light"),l=S(i),a=t??y(e,l);return n.jsx("div",{style:{display:"flex",alignItems:"center",width:r,padding:"8px 12px",borderRadius:i.radius,background:a.background,color:a.labelColor,transform:`scale(${a.scale})`,fontSize:14,letterSpacing:"-0.01em",boxSizing:"border-box"},children:n.jsx("span",{children:o})})}v("normal",{weights:["400","500","600","700","800"],subsets:["latin"],ignoreTooManyRequestsWarning:!0});const b=200;function M(t){return{panelBg:t.popover,panelBorder:t.border,radius:t.radius,itemCtx:S(t)}}function k(t,e){return t==="opened"?{opacity:1,scale:1,translateY:0}:{opacity:0,scale:.95,translateY:-4}}function O(t,e,o){return t===o?"press":t===e?"hover":"idle"}function B({state:t="closed",style:e,items:o=["Back","Reload","Save As…","Inspect"],highlightedIndex:r=-1,pressedIndex:s=-1,itemStyles:i,theme:l,className:a}){const u=f(l,"light"),c=M(u),d=e??k(t);return n.jsx("div",{className:a,style:{width:b,opacity:d.opacity,transformOrigin:"top left",transform:`translateY(${d.translateY}px) scale(${d.scale})`,background:c.panelBg,border:`1px solid ${c.panelBorder}`,borderRadius:c.radius+2,padding:4,display:"flex",flexDirection:"column",gap:2,boxShadow:"0 12px 32px -8px rgba(0,0,0,0.18)",boxSizing:"border-box",fontFamily:"Geist, -apple-system, BlinkMacSystemFont, sans-serif"},children:o.map((p,m)=>{const _=i?.[m]??y(O(m,r,s),c.itemCtx);return n.jsx(j,{style:_,label:p,width:b-8,theme:l},p)})})}const D=10;function F(t,e,o){return{opacity:t.opacity+(e.opacity-t.opacity)*o,scale:t.scale+(e.scale-t.scale)*o,translateY:t.translateY+(e.translateY-t.translateY)*o}}function K(t,e={}){const{theme:o,mode:r,speed:s=1,defaultDuration:i=D}=e,l=f(o,r);M(l);const{from:a,to:u,progress:c}=R(t,"closed",s,i),d=I.out(c);return F(k(a),k(u),d)}const X=8;function $(t,e,o){return{scale:t.scale+(e.scale-t.scale)*o,background:w(t.background,e.background,o),labelColor:w(t.labelColor,e.labelColor,o)}}function A(t,e={}){const{theme:o,mode:r,primary:s,speed:i=1,defaultDuration:l=X}=e,a=f({...o,...s?{primary:s}:{}},r),u=S(a),{from:c,to:d,progress:p}=R(t,"idle",i,l),m=I.out(p);return $(y(c,u),y(d,u),m)}v("normal",{weights:["400","500","600","700","800"],subsets:["latin"],ignoreTooManyRequestsWarning:!0});const x=660,h=385,g=x+70,C=h+60,Z=["items"],tt=(t={})=>{const e=Y([{at:0,x:80,y:60},{at:30,x,y:h,duration:26},{at:42,x,y:h,click:!0,duration:0},{at:58,x:g,y:C,duration:14},{at:72,x:g,y:C,click:!0,duration:0},{at:104,x:g+180,y:C+80,duration:20}]),o=K([{at:44,state:"opened",duration:10},{at:92,state:"closed",duration:10}]),r=W([{at:60,state:"hover"},{at:72,state:"press"},{at:82,state:"idle"}],"idle"),s=A([{at:0,state:r}]),i=t.items??["Back","Reload","Save As…","Inspect"];return n.jsxs("div",{style:{position:"relative",width:"100%",height:"100%"},children:[n.jsxs("div",{style:{position:"absolute",left:"50%",top:"50%",transform:"translate(-50%, -50%)",width:200,padding:"16px 20px",background:"oklch(0.97 0 0)",border:"1px solid oklch(0.9 0 0)",borderRadius:10,display:"flex",alignItems:"center",gap:12,fontFamily:"Geist, -apple-system, BlinkMacSystemFont, sans-serif"},children:[n.jsxs("svg",{width:20,height:20,viewBox:"0 0 24 24",fill:"none",children:[n.jsx("path",{d:"M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8l-6-6z",stroke:"oklch(0.55 0 0)",strokeWidth:"1.5",strokeLinecap:"round",strokeLinejoin:"round"}),n.jsx("path",{d:"M14 2v6h6",stroke:"oklch(0.55 0 0)",strokeWidth:"1.5",strokeLinecap:"round",strokeLinejoin:"round"})]}),n.jsx("span",{style:{fontSize:14,fontWeight:500,color:"oklch(0.3 0 0)"},children:"report.pdf"})]}),n.jsx("div",{style:{position:"absolute",left:x,top:h},children:n.jsx(B,{style:o,items:i,itemStyles:[void 0,s,void 0,void 0]})}),n.jsx(L,{style:e,variant:"pointer"})]})},et=(t={})=>{const e=t.items,o=[];return e!==void 0&&o.push(`items={${JSON.stringify(e)}}`),`import { Cursor } from "../remocn-ui/cursor/index";
import { useCursorPath } from "../remocn-ui/cursor/use-cursor-path";
import { ContextMenu } from "../remocn-ui/context-menu/index";
import { useContextMenuTransition } from "../remocn-ui/context-menu/use-context-menu-transition";
import { useDropdownMenuItemTransition } from "../remocn-ui/dropdown-menu-item/use-dropdown-menu-item-transition";
import { useCurrentState } from "../remocn-ui/core/index";

// The context menu's top-left corner sits at the cursor click point.
const CLICK_X = 340;
const CLICK_Y = 200;
// Row 1 ("Reload"): ~one row + paddings down, ~a third across the 200px panel.
const ROW1_X = CLICK_X + 70;
const ROW1_Y = CLICK_Y + 60;

export const Scene = () => {
  // Cursor eases to the card, right-clicks, then moves down onto row 1 and clicks it.
  const cursorStyle = useCursorPath([
    { at: 0,   x: 80,      y: 60      },
    { at: 30,  x: CLICK_X, y: CLICK_Y, duration: 26 },
    { at: 42,  x: CLICK_X, y: CLICK_Y, click: true, duration: 0 },
    { at: 58,  x: ROW1_X,  y: ROW1_Y,  duration: 14 },
    { at: 72,  x: ROW1_X,  y: ROW1_Y,  click: true, duration: 0 },
    { at: 104, x: ROW1_X + 180, y: ROW1_Y + 80, duration: 20 },
  ]);

  // Menu opens at the click point, closes after the row interaction.
  const menuStyle = useContextMenuTransition([
    { at: 44,  state: "opened", duration: 10 },
    { at: 92,  state: "closed", duration: 10 },
  ]);

  // Animate row 1 ("Reload"): idle → hover → press → idle.
  const rowState = useCurrentState(
    [
      { at: 60, state: "hover" },
      { at: 72, state: "press" },
      { at: 82, state: "idle"  },
    ],
    "idle",
  );
  const rowStyle = useDropdownMenuItemTransition([{ at: 0, state: rowState }]);

  return (
    <div style={{ position: "relative", width: "100%", height: "100%" }}>
      {/* File card — right-click target */}
      <div
        style={{
          position: "absolute",
          left: "50%",
          top: "50%",
          transform: "translate(-50%, -50%)",
          width: 200,
          padding: "16px 20px",
          background: "oklch(0.97 0 0)",
          border: "1px solid oklch(0.9 0 0)",
          borderRadius: 10,
        }}
      >
        report.pdf
      </div>

      {/* Context menu positioned at the click point — caller owns placement. */}
      <div style={{ position: "absolute", left: CLICK_X, top: CLICK_Y }}>
        <ContextMenu${o.length?`
          ${o.join(`
          `)}`:""}
          style={menuStyle}
          itemStyles={[undefined, rowStyle, undefined, undefined]}
        />
      </div>

      <Cursor style={cursorStyle} variant="pointer" />
    </div>
  );
};`};export{tt as ContextMenuExampleScene,et as contextMenuExampleCode,Z as contextMenuExampleControls};
