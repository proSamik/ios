import{y as i}from"./index-C7W26WUu.js";import{u as j,C as N}from"./use-cursor-path--f93CLWx.js";import{l as H}from"./Geist-D1Z_Av5I.js";import{m as D}from"./color-eOwqtwK9.js";import{u as L}from"./theme-BrbYWkz1.js";import{c as I}from"./snapcn-remotion-Bpg4y98l.js";import"./index-BaFpIp0v.js";import{e as T}from"./motion-DgZd-SWg.js";import{c as C}from"./timeline-9-3E3dgK.js";import"./ABeeZee-zf0hehwd-DQCfDa4J.js";H("normal",{weights:["400","500","600","700","800"],subsets:["latin"],ignoreTooManyRequestsWarning:!0});const k=1,z=24,v=4,_=4;function A(e,n,r){return Math.min(r,Math.max(n,e))}function b(e){switch(e){case"hover":return{handleScale:1.15,handleRingOpacity:1};case"press":return{handleScale:1.25,handleRingOpacity:1};default:return{handleScale:1,handleRingOpacity:0}}}function F(e){return{containerBg:e.background,border:e.border,panelBg:e.muted,grip:e.border,ring:D(e.ring,e.background,.6),placeholderFg:e.mutedForeground,radius:e.radius}}function X(e,n){const r=b(n);return{ratio:e,handleScale:r.handleScale,handleRingOpacity:r.handleRingOpacity}}function O({label:e,color:n}){return i.jsx("div",{style:{width:"100%",height:"100%",display:"flex",alignItems:"center",justifyContent:"center",fontSize:13,fontWeight:500,letterSpacing:"-0.01em",color:n},children:e})}function P({first:e,second:n,direction:r="horizontal",ratio:t=.5,handleState:l="idle",style:o,minRatio:d=.15,maxRatio:s=.85,width:p=440,height:c=240,theme:f,className:x}){const g=L(f,"light"),a=F(g),h=o??X(t,l),u=A(h.ratio,d,s)*100,m=r==="horizontal",R=m?v:z,E=m?z:v;return i.jsx("div",{className:x,style:{position:"absolute",inset:0,display:"flex",alignItems:"center",justifyContent:"center",background:"transparent",fontFamily:"Geist, -apple-system, BlinkMacSystemFont, sans-serif"},children:i.jsxs("div",{style:{position:"relative",width:p,height:c,display:"flex",flexDirection:m?"row":"column",background:a.containerBg,border:`1px solid ${a.border}`,borderRadius:a.radius,overflow:"hidden",boxSizing:"border-box"},children:[i.jsx("div",{style:{flex:"none",[m?"width":"height"]:`${u}%`,background:a.panelBg,overflow:"hidden"},children:e??i.jsx(O,{label:"Panel one",color:a.placeholderFg})}),i.jsxs("div",{style:{position:"relative",flex:"none",[m?"width":"height"]:k,background:a.border},children:[i.jsx("div",{style:{position:"absolute",left:"50%",top:"50%",width:R+_*2,height:E+_*2,transform:`translate(-50%, -50%) scale(${h.handleScale})`,borderRadius:999,background:a.ring,opacity:h.handleRingOpacity}}),i.jsx("div",{style:{position:"absolute",left:"50%",top:"50%",width:R,height:E,transform:`translate(-50%, -50%) scale(${h.handleScale})`,borderRadius:999,background:a.grip}})]}),i.jsx("div",{style:{flex:"1 1 0",background:a.panelBg,overflow:"hidden"},children:n??i.jsx(O,{label:"Panel two",color:a.placeholderFg})})]})})}const w=18;function G(e,n={}){const{speed:r=1}=n,t=I()*r;return B(e,t,n)}function Y(e,n,r){const t=e.filter(a=>a.ratio!==void 0);if(t.length===0)return .5;const l=t[0];if(n<=l.at)return l.ratio;let o=t.length-1;for(let a=1;a<t.length;a++)if(t[a].at>n){o=a;break}const d=n>=t[t.length-1].at,s=d?t[t.length-1]:t[o],p=d?t[t.length-1]:t[o-1],c=s.duration??r,f=T[s.easing??"out"],x=s.at-c,g=d||c<=0?1:f(C((n-x)/c));return p.ratio+(s.ratio-p.ratio)*g}function $(e,n,r){const t=e.filter(u=>u.handleState!==void 0);if(t.length===0)return b("idle");const l=t[0];if(n<=l.at)return b(l.handleState);let o=t.length-1;for(let u=1;u<t.length;u++)if(t[u].at>n){o=u;break}const d=n>=t[t.length-1].at,s=d?t[t.length-1]:t[o],p=d?t[t.length-1]:t[o-1],c=s.duration??r,f=T[s.easing??"out"],x=s.at-c,g=d||c<=0?1:f(C((n-x)/c)),a=b(p.handleState),h=b(s.handleState);return{handleScale:a.handleScale+(h.handleScale-a.handleScale)*g,handleRingOpacity:a.handleRingOpacity+(h.handleRingOpacity-a.handleRingOpacity)*g}}function B(e,n,r={}){const{defaultDuration:t=w}=r,l=Y(e,n,t),o=$(e,n,t);return{ratio:l,handleScale:o.handleScale,handleRingOpacity:o.handleRingOpacity}}const S=640,M=750,W=530,y=360,at=["direction"],rt=(e={})=>{const n=j([{at:0,x:80,y:60},{at:32,x:S,y,duration:28},{at:44,x:S,y,press:!0,duration:0},{at:84,x:M,y,press:!0,duration:40},{at:132,x:W,y,press:!0,duration:48},{at:176,x:S,y,press:!0,duration:44},{at:184,x:S,y,duration:0}]),r=G([{at:0,ratio:.5,handleState:"idle"},{at:32,handleState:"hover",duration:8},{at:46,handleState:"press",duration:4},{at:44,ratio:.5},{at:84,ratio:.75,duration:40,easing:"inOut"},{at:132,ratio:.25,duration:48,easing:"inOut"},{at:176,ratio:.5,duration:44,easing:"inOut"},{at:184,handleState:"idle",duration:8}]);return i.jsxs("div",{style:{position:"relative",width:"100%",height:"100%"},children:[i.jsx(P,{style:r,direction:e.direction??"horizontal"}),i.jsx(N,{style:n,variant:"pointer"})]})},it=(e={})=>{const n=e.direction,r=[];return n!==void 0&&n!=="horizontal"&&r.push(`direction="${n}"`),`import { Cursor } from "../remocn-ui/cursor/index";
import { useCursorPath } from "../remocn-ui/cursor/use-cursor-path";
import { Resizable } from "../remocn-ui/resizable/index";
import { useResizableTransition } from "../remocn-ui/resizable/use-resizable-transition";

const X_CENTER = 640;
const X_RIGHT = 750;
const X_LEFT = 530;
const HANDLE_Y = 360;

export const Scene = () => {

  const cursorStyle = useCursorPath([
    { at: 0,   x: 80,       y: 60       },
    { at: 32,  x: X_CENTER, y: HANDLE_Y, duration: 28 },
    { at: 44,  x: X_CENTER, y: HANDLE_Y, press: true, duration: 0 },
    { at: 84,  x: X_RIGHT,  y: HANDLE_Y, press: true, duration: 40 },
    { at: 132, x: X_LEFT,   y: HANDLE_Y, press: true, duration: 48 },
    { at: 176, x: X_CENTER, y: HANDLE_Y, press: true, duration: 44 },
    { at: 184, x: X_CENTER, y: HANDLE_Y, duration: 0 },
  ]);

  const resizableStyle = useResizableTransition([
    { at: 0,   ratio: 0.5, handleState: "idle"  },
    { at: 32,  handleState: "hover", duration: 8  },
    { at: 46,  handleState: "press", duration: 4  },
    { at: 44,  ratio: 0.5 },
    { at: 84,  ratio: 0.75, duration: 40, easing: "inOut" },
    { at: 132, ratio: 0.25, duration: 48, easing: "inOut" },
    { at: 176, ratio: 0.5,  duration: 44, easing: "inOut" },
    { at: 184, handleState: "idle", duration: 8 },
  ]);

  return (
    <div style={{ position: "relative", width: "100%", height: "100%" }}>
      <Resizable${r.length?`
      ${r.join(`
      `)}
      `:""}style={resizableStyle} />
      <Cursor style={cursorStyle} variant="pointer" />
    </div>
  );
};`};export{rt as ResizableExampleScene,it as resizableExampleCode,at as resizableExampleControls};
