import{y as r}from"./index-C7W26WUu.js";import{l as C}from"./Geist-D1Z_Av5I.js";import{m as v}from"./color-eOwqtwK9.js";import{u as D}from"./theme-BrbYWkz1.js";import{c as y}from"./timeline-9-3E3dgK.js";import{c as T}from"./snapcn-remotion-Bpg4y98l.js";import"./index-BaFpIp0v.js";import{e as A}from"./motion-DgZd-SWg.js";import"./ABeeZee-zf0hehwd-DQCfDa4J.js";C("normal",{weights:["400","500","600","700","800"],subsets:["latin"],ignoreTooManyRequestsWarning:!0});const E=["Account","Plan","Done"],p=36,x=14;function L(t){return{primary:t.primary,primaryFg:t.primaryForeground,mutedBg:t.muted,border:t.border,mutedFg:t.mutedForeground,foreground:t.foreground}}function I(t){return{position:t}}function P(t,e){const o=y(e-t),s=o,a=Math.floor(e)===t&&o<1;return{fill:o,checkDraw:s,active:a}}function B(t,e){return y(e-t)}function R({steps:t=E,activeIndex:e=0,style:o,orientation:s="horizontal",theme:a,className:d}){const u=D(a,"light"),n=L(u),c=(o??I(e)).position;return r.jsx("div",{className:d,style:{position:"absolute",inset:0,display:"flex",alignItems:"center",justifyContent:"center",background:"transparent",fontFamily:"Geist, -apple-system, BlinkMacSystemFont, sans-serif"},children:r.jsx("div",{style:{display:"flex",alignItems:"flex-start"},children:t.map((f,l)=>{const{fill:m,checkDraw:g,active:i}=P(l,c),S=m>=1,b=v(n.mutedBg,n.primary,m),j=v(n.border,n.primary,m),k=1-g,F=i||S?n.foreground:n.mutedFg,w=l===t.length-1;return r.jsxs("div",{style:{display:"flex",alignItems:"flex-start"},children:[r.jsxs("div",{style:{display:"flex",flexDirection:"column",alignItems:"center",gap:8,width:p+24},children:[r.jsxs("div",{style:{position:"relative",width:p,height:p,borderRadius:"50%",background:b,border:`2px solid ${i?n.primary:j}`,boxSizing:"border-box",display:"flex",alignItems:"center",justifyContent:"center"},children:[r.jsx("span",{style:{position:"absolute",fontSize:14,fontWeight:600,color:F,opacity:k},children:l+1}),r.jsx("svg",{width:p,height:p,viewBox:"0 0 24 24",fill:"none",children:r.jsx("path",{d:"M5 12.5l4.5 4.5L19 7",stroke:n.primaryFg,strokeWidth:"2.6",strokeLinecap:"round",strokeLinejoin:"round",pathLength:x,strokeDasharray:x,strokeDashoffset:x*(1-g)})})]}),r.jsx("span",{style:{fontSize:13,fontWeight:500,letterSpacing:"-0.01em",color:i||S?n.foreground:n.mutedFg,whiteSpace:"nowrap"},children:f})]}),!w&&r.jsx("div",{style:{position:"relative",width:64,height:2,marginTop:p/2-1,background:n.border,overflow:"hidden"},children:r.jsx("div",{style:{position:"absolute",left:0,top:0,bottom:0,width:`${B(l,c)*100}%`,background:n.primary}})})]},f)})})})}const _=24;function $(t,e={}){const{speed:o=1}=e,s=T()*o;return z(t,s,e)}function z(t,e,o={}){const{defaultDuration:s=_}=o;if(t.length===0)return{position:0};const a=t[0];if(e<=a.at)return{position:a.index};let d=t.length-1;for(let i=1;i<t.length;i++)if(t[i].at>e){d=i;break}const u=e>=t[t.length-1].at,n=u?t[t.length-1]:t[d],h=u?t[t.length-1]:t[d-1],c=n.duration??s,f=A[n.easing??"out"],l=n.at-c,m=u||c<=0?1:f(y((e-l)/c));return{position:h.index+(n.index-h.index)*m}}const K=["steps"],Q=(t={})=>{const e=$([{at:0,index:0},{at:50,index:1,duration:24},{at:110,index:2,duration:24}]);return r.jsx("div",{style:{position:"relative",width:"100%",height:"100%"},children:r.jsx(R,{style:e,steps:t.steps??["Account","Plan","Done"]})})},V=(t={})=>{const e=t.steps,o=[];return e!==void 0&&o.push(`steps={${JSON.stringify(e)}}`),`import { Stepper } from "../remocn-ui/stepper/index";
import { useStepperTransition } from "../remocn-ui/stepper/use-stepper-transition";

export const Scene = () => {
  // Advance through 3 steps: "Account" → "Plan" → "Done".
  // Start explicitly at index 0; each step arrives after a 24-frame ease.
  const stepperStyle = useStepperTransition([
    { at: 0,   index: 0 },
    { at: 50,  index: 1, duration: 24 },
    { at: 110, index: 2, duration: 24 },
  ]);

  return (
    <div style={{ position: "relative", width: "100%", height: "100%" }}>
      <Stepper${o.length?`
        ${o.join(`
        `)}
        `:""}style={stepperStyle} />
    </div>
  );
};`};export{Q as StepperExampleScene,V as stepperExampleCode,K as stepperExampleControls};
