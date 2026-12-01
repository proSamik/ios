import{y as o}from"./index-C7W26WUu.js";import{u as d,B as l}from"./use-button-transition-CBUhICPe.js";import{u as c,C as p}from"./use-cursor-path--f93CLWx.js";import{u as m,T as h}from"./use-toast-transition-R1NV1cS5.js";import"./Geist-D1Z_Av5I.js";import"./ABeeZee-zf0hehwd-DQCfDa4J.js";import"./snapcn-remotion-Bpg4y98l.js";import"./color-eOwqtwK9.js";import"./index-BaFpIp0v.js";import"./theme-BrbYWkz1.js";import"./motion-DgZd-SWg.js";import"./timeline-9-3E3dgK.js";const n=620,u=360,_=["title","description","variant"],Y=(t={})=>{const s=c([{at:0,x:80,y:60},{at:40,x:n,y:u,duration:28},{at:68,x:n,y:u,click:!0,duration:0}]),i=d([{at:40,state:"hover",duration:16},{at:62,state:"press",duration:8},{at:76,state:"idle",duration:10}]),e=m([{at:84,state:"visible",duration:12},{at:144,state:"hidden",duration:12}]);return o.jsxs("div",{style:{position:"relative",width:"100%",height:"100%"},children:[o.jsx("div",{style:{width:"100%",position:"absolute",left:"50%",top:"50%",transform:"translate(-50%, -50%)"},children:o.jsx(l,{label:"Show toast",style:i})}),o.jsx("div",{style:{position:"absolute",right:24,bottom:24},children:o.jsx(h,{title:t.title??"Changes saved",description:t.description??"Your profile has been updated.",variant:t.variant??"success",style:e})}),o.jsx(p,{style:s,variant:"pointer"})]})},k=(t={})=>{const s=t.title,i=t.description,e=t.variant,r=[];s!==void 0&&s!=="Changes saved"&&r.push(`title="${s}"`),i!==void 0&&i!=="Your profile has been updated."&&r.push(`description="${i}"`),e!==void 0&&e!=="success"&&r.push(`variant="${e}"`);const a=r.length?`
          ${r.join(`
          `)}
        `:"";return`import { Cursor } from "../remocn-ui/cursor/index";
import { useCursorPath } from "../remocn-ui/cursor/use-cursor-path";
import { Button } from "../remocn-ui/button/index";
import { useButtonTransition } from "../remocn-ui/button/use-button-transition";
import { Toast } from "../remocn-ui/toast/index";
import { useToastTransition } from "../remocn-ui/toast/use-toast-transition";

const BTN_X = 320;
const BTN_Y = 180;

export const Scene = () => {
  // Cursor moves to the button and clicks it at frame 68.
  const cursorStyle = useCursorPath([
    { at: 0,  x: 80,  y: 60 },
    { at: 40, x: BTN_X, y: BTN_Y, duration: 28 },
    { at: 68, x: BTN_X, y: BTN_Y, click: true, duration: 0 },
  ]);

  // Button responds to the cursor: hover → press → back to idle.
  const buttonStyle = useButtonTransition([
    { at: 40, state: "hover",   duration: 16 },
    { at: 62, state: "press",   duration: 8  },
    { at: 76, state: "idle",    duration: 10 },
  ]);

  // Toast slides in after the click, holds ~60 frames, then auto-dismisses.
  const toastStyle = useToastTransition([
    { at: 84,  state: "visible", duration: 12 },
    { at: 144, state: "hidden",  duration: 12 },
  ]);

  return (
    <div style={{ position: "relative", width: "100%", height: "100%" }}>
      <div
        style={{
          position: "absolute",
          left: "50%",
          top: "50%",
          transform: "translate(-50%, -50%)",
        }}
      >
        <Button label="Show toast" style={buttonStyle} />
      </div>

      <div style={{ position: "absolute", right: 24, bottom: 24 }}>
        <Toast${a===""?`
          title="Changes saved"
          description="Your profile has been updated."
          variant="success"
        `:a}style={toastStyle} />
      </div>

      <Cursor style={cursorStyle} variant="pointer" />
    </div>
  );
};`};export{Y as ToastExampleScene,k as toastExampleCode,_ as toastExampleControls};
