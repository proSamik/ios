import{y as n}from"./index-C7W26WUu.js";import"./index-BaFpIp0v.js";import{u as r}from"./theme-BrbYWkz1.js";import"./snapcn-remotion-Bpg4y98l.js";import{T as s}from"./index-CJCXYb98.js";const x=["dotCount","size","amplitude"],g=(t={})=>{const i=r(void 0,"light");return n.jsx("div",{style:{position:"relative",width:"100%",height:"100%",display:"flex",alignItems:"center",justifyContent:"center"},children:n.jsx("div",{style:{display:"inline-flex",alignItems:"center",padding:"18px 22px",background:i.muted,borderRadius:18,color:i.mutedForeground},children:n.jsx(s,{dotCount:t.dotCount??3,size:t.size??8,amplitude:t.amplitude??5})})})},y=(t={})=>{const i=t.dotCount??3,e=t.size??8,d=t.amplitude??5,o=[];return i!==3&&o.push(`      dotCount={${i}}`),e!==8&&o.push(`      size={${e}}`),d!==5&&o.push(`      amplitude={${d}}`),`import { TypingIndicator } from "../remocn-ui/typing-indicator/index";

export const Scene = () => (
  <div
    style={{
      display: "inline-flex",
      padding: "18px 22px",
      background: "var(--muted)",
      borderRadius: 18,
    }}
  >
    <TypingIndicator${o.length>0?`
${o.join(`
`)}
    `:" "}/>
  </div>
);`};export{g as TypingIndicatorExampleScene,y as typingIndicatorExampleCode,x as typingIndicatorExampleControls};
