import{y as r}from"./index-C7W26WUu.js";import{u as n,C as u}from"./use-cursor-path--f93CLWx.js";import{u as l,S as d}from"./use-slider-transition-DOAroJQz.js";import"./index-BaFpIp0v.js";import"./theme-BrbYWkz1.js";import"./snapcn-remotion-Bpg4y98l.js";import"./motion-DgZd-SWg.js";import"./timeline-9-3E3dgK.js";import"./Geist-D1Z_Av5I.js";import"./ABeeZee-zf0hehwd-DQCfDa4J.js";import"./color-eOwqtwK9.js";const a=544,i=736,s=360,B=["showValue"],H=(o={})=>{const t=n([{at:0,x:80,y:60},{at:30,x:a,y:s,duration:26},{at:44,x:a,y:s,press:!0,duration:0},{at:100,x:i,y:s,press:!0,duration:56},{at:108,x:i,y:s,duration:0}]),e=l([{at:0,value:20,thumbState:"idle"},{at:30,thumbState:"hover",duration:8},{at:44,thumbState:"press",duration:6},{at:44,value:20},{at:100,value:80,duration:56,easing:"inOut"},{at:108,thumbState:"idle",duration:8}]);return r.jsxs("div",{style:{position:"relative",width:"100%",height:"100%"},children:[r.jsx("div",{style:{position:"absolute",left:"50%",top:"50%",transform:"translate(-50%, -50%)"},children:r.jsx(d,{style:e,width:320,showValue:o.showValue??!0})}),r.jsx(u,{style:t,variant:"pointer"})]})},U=(o={})=>{const t=o.showValue,e=[];return t!==void 0&&t!==!0&&e.push(`showValue={${t}}`),`import { Cursor } from "../remocn-ui/cursor/index";
import { useCursorPath } from "../remocn-ui/cursor/use-cursor-path";
import { Slider } from "../remocn-ui/slider/index";
import { useSliderTransition } from "../remocn-ui/slider/use-slider-transition";

// Track is 320px wide, centered on the canvas.
// Adjust these to match your canvas dimensions and slider position.
const THUMB_START_X = 544; // canvas x at value 20
const THUMB_END_X   = 736; // canvas x at value 80
const THUMB_Y       = 360; // canvas y of track center

export const Scene = () => {
  // Cursor eases to the thumb, holds press, drags to the right, then releases.
  const cursorStyle = useCursorPath([
    { at: 0,   x: 80,           y: 60      },
    { at: 30,  x: THUMB_START_X, y: THUMB_Y, duration: 26 },
    { at: 44,  x: THUMB_START_X, y: THUMB_Y, press: true,  duration: 0 },
    { at: 100, x: THUMB_END_X,   y: THUMB_Y, press: true,  duration: 56 },
    { at: 108, x: THUMB_END_X,   y: THUMB_Y, duration: 0 },
  ]);

  // Slider dual-channel: value eases 20 → 80 in sync with the cursor drag;
  // thumb visual transitions idle → hover → press → idle.
  const sliderStyle = useSliderTransition([
    { at: 0,   value: 20, thumbState: "idle"  },
    { at: 30,  thumbState: "hover", duration: 8 },
    { at: 44,  thumbState: "press", duration: 6 },
    { at: 44,  value: 20 },
    // Match the cursor's default inOut easing so the thumb tracks the cursor exactly.
    { at: 100, value: 80,           duration: 56, easing: "inOut" },
    { at: 108, thumbState: "idle",  duration: 8 },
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
        <Slider style={sliderStyle} width={320}${e.length?` ${e.join(" ")}`:""} />
      </div>
      <Cursor style={cursorStyle} variant="pointer" />
    </div>
  );
};`};export{H as SliderExampleScene,U as sliderExampleCode,B as sliderExampleControls};
