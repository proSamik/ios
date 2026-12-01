import{y as e}from"./index-C7W26WUu.js";import{u,B as l}from"./use-button-transition-CBUhICPe.js";import{u as c,C as p}from"./use-cursor-path--f93CLWx.js";import"./Geist-D1Z_Av5I.js";import"./ABeeZee-zf0hehwd-DQCfDa4J.js";import"./snapcn-remotion-Bpg4y98l.js";import"./color-eOwqtwK9.js";import"./index-BaFpIp0v.js";import"./theme-BrbYWkz1.js";import"./motion-DgZd-SWg.js";import"./timeline-9-3E3dgK.js";const n=620,a=360,N=["variant","size","rippleColor"],_=(t={})=>{const r=c([{at:0,x:80,y:60},{at:40,x:n,y:a,duration:28},{at:72,x:n,y:a,click:!0,duration:0}]),o=u([{at:40,state:"hover",duration:16},{at:68,state:"press",duration:8},{at:76,state:"loading",duration:6},{at:108,state:"success",duration:16}]);return e.jsxs("div",{style:{position:"relative",width:"100%",height:"100%"},children:[e.jsx("div",{style:{position:"absolute",left:"50%",top:"50%",transform:"translate(-50%, -50%)"},children:e.jsx(l,{label:"Continue",style:o})}),e.jsx(p,{style:r,variant:t.variant??"arrow",size:t.size??28,rippleColor:t.rippleColor})]})},P=(t={})=>{const r=t.variant,o=t.size,i=t.rippleColor,s=[];return r!==void 0&&r!=="arrow"&&s.push(`variant="${r}"`),o!==void 0&&o!==28&&s.push(`size={${o}}`),i!==void 0&&i!=="#171717"&&s.push(`rippleColor="${i}"`),`import { Cursor } from "../remocn-ui/cursor/index";
import { useCursorPath } from "../remocn-ui/cursor/use-cursor-path";
import { Button } from "../remocn-ui/button/index";
import { useButtonTransition } from "../remocn-ui/button/use-button-transition";

const BTN_X = 280;
const BTN_Y = 160;

export const Scene = () => {
  // The cursor is value-channel driven: useCursorPath reads the frame and
  // returns the animated CursorStyle; <Cursor> itself stays pure.
  const cursorStyle = useCursorPath([
    { at: 0, x: 80, y: 60 },
    { at: 40, x: BTN_X, y: BTN_Y, duration: 28 },
    { at: 72, x: BTN_X, y: BTN_Y, click: true, duration: 0 },
  ]);

  // Button timeline is frame-synced with the cursor path above.
  const buttonStyle = useButtonTransition([
    { at: 40, state: "hover", duration: 16 },
    { at: 68, state: "press", duration: 8 },
    { at: 76, state: "loading", duration: 6 },
    { at: 108, state: "success", duration: 16 },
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
        <Button label="Continue" style={buttonStyle} />
      </div>
      <Cursor style={cursorStyle}${s.length?` ${s.join(" ")}`:""} />
    </div>
  );
};`};export{_ as CursorExampleScene,P as cursorExampleCode,N as cursorExampleControls};
